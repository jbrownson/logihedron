import ARKit
import CompositorServices
import MetalKit
import SwiftUI

struct ShellConfiguration: CompositorLayerConfiguration {
    func makeConfiguration(capabilities: LayerRenderer.Capabilities,
                           configuration: inout LayerRenderer.Configuration) {
        configuration.colorFormat = .bgra8Unorm_srgb
        configuration.depthFormat = .depth32Float
        let foveation = capabilities.supportsFoveation
        let layouts=capabilities.supportedLayouts(options:foveation ? [.foveationEnabled] : [])
        configuration.isFoveationEnabled=foveation
        configuration.layout=layouts.contains(.layered) ? .layered : .dedicated
    }
}

private struct Eye {
    var projection=matrix_identity_float4x4
    var view=matrix_identity_float4x4
}
private struct Uniforms {
    var left=Eye(), right=Eye()
    var model=matrix_identity_float4x4
    var info=SIMD4<Int32>.zero
}

enum LaunchFailure: String, LocalizedError {
    case data="The puzzle data is missing."
    case gpu="Metal could not prepare the board."
    case tracking="Vision Pro could not start head tracking."
    var errorDescription: String? { rawValue }
}

// The render thread exclusively owns the scene once start() hands it off.
// The only shared mutable object is the locked input queue.
final class Renderer: @unchecked Sendable {
    private let layer: LayerRenderer
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private let atlas: MTLTexture
    private let vertices: MTLBuffer
    private var flags: MTLBuffer
    private var revision = 0
    private var board: Board
    private var controls: Controls
    private let inputs=InputQueue()
    private let session=ARKitSession()
    private let tracking=WorldTrackingProvider()
    private var center: V3?
    private var done=false
    private let finished: @MainActor (Bool) -> Void

    @MainActor init(layer:LayerRenderer,board:Board,gain:Float,coast:Float,
                    finished:@escaping @MainActor (Bool)->Void) throws {
        self.layer=layer
        self.board=board
        self.finished=finished
        controls=Controls(gain:gain,coast:coast)
        let device=layer.device
        guard let queue=device.makeCommandQueue(), let lib=device.makeDefaultLibrary(),
              let vertex=lib.makeFunction(name:"shellVertex"), let fragment=lib.makeFunction(name:"shellFragment"),
              let buffer=device.makeBuffer(bytes:board.vertices,length:board.vertices.count*MemoryLayout<Vertex>.stride),
              let flags=device.makeBuffer(bytes:board.flags(),length:board.cells.count*4) else {throw LaunchFailure.gpu}
        self.queue=queue
        self.vertices=buffer
        self.flags=flags
        let desc=MTLRenderPipelineDescriptor()
        desc.vertexFunction=vertex
        desc.fragmentFunction=fragment
        desc.colorAttachments[0].pixelFormat=layer.configuration.colorFormat
        desc.depthAttachmentPixelFormat=layer.configuration.depthFormat
        if layer.configuration.layout == .layered {
            desc.maxVertexAmplificationCount=layer.properties.viewCount
        }
        pipeline=try device.makeRenderPipelineState(descriptor:desc)
        let z=MTLDepthStencilDescriptor()
        z.isDepthWriteEnabled=true
        z.depthCompareFunction = .greater
        guard let depth=device.makeDepthStencilState(descriptor:z) else {throw LaunchFailure.gpu}
        self.depth=depth
        atlas=try Self.makeDigits(device)
        let input=inputs
        layer.onSpatialEvent = { events in input.accept(events) }
    }

    @MainActor private static func makeDigits(_ device: MTLDevice) throws -> MTLTexture {
        let format=UIGraphicsImageRendererFormat()
        format.scale=1
        format.opaque=false
        let draw=UIGraphicsImageRenderer(size:CGSize(width:1024,height:128),format:format)
        let image=draw.image { _ in
            let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:96,weight:.medium),
                                                   .foregroundColor:UIColor.white]
            for i in 0...6 {
                let text=String(i) as NSString
                let size=text.size(withAttributes:attrs)
                text.draw(at:CGPoint(x:CGFloat(128*i+64)-size.width/2,y:64-size.height/2),withAttributes:attrs)
            }
        }
        guard let cg=image.cgImage else {throw LaunchFailure.gpu}
        return try MTKTextureLoader(device:device).newTexture(cgImage:cg,options:[
            .origin:MTKTextureLoader.Origin.topLeft,.generateMipmaps:true,.SRGB:false])
    }

    @MainActor func start() async throws {
        if WorldTrackingProvider.isSupported {
            try await session.run([tracking])
        } else {
            #if !targetEnvironment(simulator)
            throw LaunchFailure.tracking
            #endif
        }
        Thread.detachNewThread { [self] in
            Thread.current.name="Logihedron renderer"
            Thread.current.qualityOfService = .userInteractive
            while layer.state != .invalidated && !done {
                if layer.state == .paused {
                    controls.cancel()
                    _ = inputs.drain()
                    layer.waitUntilRunning()
                    continue
                }
                autoreleasepool { renderFrame() }
            }
            session.stop()
            let solved=board.complete
            Task { @MainActor [finished] in finished(solved) }
        }
    }

    private func renderFrame(){
        guard let frame=layer.queryNextFrame() else {return}
        frame.startUpdate()
        frame.endUpdate()
        guard let prediction=frame.predictTiming() else {return}
        LayerRenderer.Clock().wait(until:prediction.optimalInputTime)
        let drawables:[LayerRenderer.Drawable]
        if #available(visionOS 26,*) { drawables=frame.queryDrawables() }
        else { drawables=[frame.queryDrawable()].compactMap { $0 } }
        guard let first=drawables.first, let buffer=queue.makeCommandBuffer() else {return}
        frame.startSubmission()
        defer {frame.endSubmission()}
        // Sample after the compositor wait to minimize the age of hand input.
        let pose=anchor(first)
        if center == nil, let pose { center=pose.originFromAnchorTransform.columns.3.xyz }
        let origin=center ?? .zero
        for sample in inputs.drain() {
            if controls.process(sample,center:origin,board:&board){done=true}
        }
        controls.update(CACurrentMediaTime())
        if revision != board.revision,
           let next=layer.device.makeBuffer(bytes:board.flags(),length:board.cells.count*4){
            flags=next
            revision=board.revision
        }
        for (i,drawable) in drawables.enumerated() {
            let deviceAnchor=i==0 ? pose : anchor(drawable)
            drawable.deviceAnchor=deviceAnchor
            draw(drawable,command:buffer,head:deviceAnchor?.originFromAnchorTransform ?? matrix_identity_float4x4,center:origin)
            drawable.encodePresent(commandBuffer:buffer)
        }
        buffer.commit()
    }

    private func anchor(_ drawable:LayerRenderer.Drawable)->DeviceAnchor? {
        guard tracking.state == .running else {return nil}
        let duration=LayerRenderer.Clock.Instant.epoch.duration(to:drawable.frameTiming.presentationTime).components
        let seconds=Double(duration.seconds)+Double(duration.attoseconds)*1e-18
        return tracking.queryDeviceAnchor(atTimestamp:seconds)
    }

    private func draw(_ drawable:LayerRenderer.Drawable,command:MTLCommandBuffer,head:simd_float4x4,center:V3){
        let views=drawable.views
        guard !views.isEmpty else {return}
        func eye(_ i:Int)->Eye {
            Eye(projection:drawable.computeProjection(viewIndex:i), view:simd_inverse(head*views[i].transform))
        }
        let layered=layer.configuration.layout == .layered
        var u=Uniforms()
        u.model=simd_float4x4(controls.orientation)
        u.model.columns.3=V4(center,1)
        let f=controls.feedback
        u.info=[f.x,f.y,board.complete ? 1 : 0,0]
        for i in 0..<(layered ? 1 : views.count) {
            let map=views[i].textureMap
            let idx=map.textureIndex
            let pass=MTLRenderPassDescriptor()
            let color=pass.colorAttachments[0]!
            color.texture=drawable.colorTextures[idx]
            color.loadAction = .clear
            color.storeAction = .store
            color.clearColor=MTLClearColorMake(0.002,0.003,0.009,1)
            pass.depthAttachment.texture=drawable.depthTextures[idx]
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.storeAction = .store
            pass.depthAttachment.clearDepth=0
            let rates=drawable.rasterizationRateMaps
            if !rates.isEmpty { pass.rasterizationRateMap=rates[min(idx,rates.count-1)] }
            if layered { pass.renderTargetArrayLength=views.count }
            guard let encoder=command.makeRenderCommandEncoder(descriptor:pass) else {continue}
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(depth)
            u.left=eye(i)
            if layered && views.count>1 {
                u.right=eye(1)
                encoder.setViewports(views.map { $0.textureMap.viewport })
                var mappings=views.indices.map {
                    MTLVertexAmplificationViewMapping(viewportArrayIndexOffset:UInt32($0),
                                                     renderTargetArrayIndexOffset:UInt32(views[$0].textureMap.sliceIndex))
                }
                encoder.setVertexAmplificationCount(views.count,viewMappings:&mappings)
            } else { encoder.setViewport(map.viewport) }
            encoder.setVertexBuffer(vertices,offset:0,index:0)
            encoder.setVertexBuffer(flags,offset:0,index:1)
            encoder.setVertexBytes(&u,length:MemoryLayout<Uniforms>.stride,index:2)
            encoder.setFragmentTexture(atlas,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:0,vertexCount:board.vertices.count)
            encoder.endEncoding()
        }
    }
}
private extension SIMD4<Float> {
    var xyz: SIMD3<Float> { [x,y,z] }
}
