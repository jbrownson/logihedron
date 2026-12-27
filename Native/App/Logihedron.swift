import SwiftUI
import CompositorServices

@main
struct Logihedron: App {
    @StateObject private var game=GameSession()
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissImmersiveSpace) private var dismissSpace

    var body: some Scene {
        WindowGroup(id:"home") {
            Lobby(game:game)
        }
        .windowResizability(.contentSize)
        ImmersiveSpace(id:"puzzle") {
            CompositorLayer(configuration:ShellConfiguration()) { @MainActor layer in
                Task { @MainActor in
                    do {
                        let board=try game.load()
                        let renderer=try Renderer(layer:layer,board:board,gain:game.gain,coast:game.coast) { solved in
                            Task { @MainActor in
                                openWindow(id:"home")
                                if solved { await dismissSpace() }
                                game.running=false
                            }
                        }
                        try await renderer.start()
                    } catch {
                        game.error=error.localizedDescription
                        openWindow(id:"home")
                        await dismissSpace()
                        game.running=false
                    }
                }
            }
        }
        .immersionStyle(selection:.constant(.full),in:.full)
    }
}

@MainActor final class GameSession: ObservableObject {
    @Published var running=false
    @Published var reset=false
    @Published var error:String?
    @Published var index=0
    @Published var gain:Float=4
    @Published var coast:Float=0.24
    let sizes=[642,1002,1442]
    func load() throws -> Board {
        guard let url=Bundle.main.url(forResource:"Boards", withExtension:"json") else {throw LaunchFailure.data}
        return try Board(data:Data(contentsOf:url),index:index)
    }
}

struct Lobby: View {
    @ObservedObject var game:GameSession
    @Environment(\.openImmersiveSpace) private var openSpace
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            HStack(spacing:14) {
                Image(systemName:"hexagon").font(.largeTitle).foregroundStyle(.mint)
                Text("LOGIHEDRON").font(.title.weight(.semibold)).tracking(4)
            }
            Text("Dots count lit neighbors that share an edge. A ring means zero. Pinch a diamond with your right hand to light it or your left to mark it. Repeat to clear.")
            Picker("Board",selection:$game.index) {
                ForEach(game.sizes.indices,id:\.self) { i in
                    Text("\(game.sizes[i]) faces").tag(i)
                }
            }.pickerStyle(.segmented)
            HStack {
                Label("Drag sensitivity",systemImage:"hand.draw").frame(width:205,alignment:.leading)
                Slider(value:$game.gain,in:1.5...7,step:0.25)
                Text("\(Int((game.gain*0.1*180/Float.pi).rounded()))° / 10 cm").monospacedDigit().frame(width:120)
            }
            HStack {
                Label("Glide",systemImage:"rotate.3d").frame(width:205,alignment:.leading)
                Slider(value:$game.coast,in:0...0.4,step:0.02)
                Text(game.coast == 0 ? "Off" : "\(Int((game.coast*1000).rounded())) ms").monospacedDigit().frame(width:120)
            }
            Text("Drag to turn the shell. Pinch to catch it. When all the edges glow mint, pinch to finish. Press the Digital Crown to leave early. Progress saves automatically.")
                .font(.callout).foregroundStyle(.secondary)
            if let error=game.error { Text(error).foregroundStyle(.orange) }
            HStack {
                Button("Reset board"){game.reset=true}
                Spacer()
                Button("Enter puzzle",systemImage:"visionpro") {
                    game.running=true
                    game.error=nil
                    Task {
                        switch await openSpace(id:"puzzle") {
                        case .opened:
                            if game.running { dismissWindow(id:"home") }
                        case .userCancelled: game.running=false
                        default:
                            game.error="The immersive space could not open. Close other immersive apps and try again."
                            game.running=false
                        }
                    }
                }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
            }
        }
        .disabled(game.running)
        .frame(width:640)
        .padding(38)
        .confirmationDialog("Clear your progress on this board?",isPresented:$game.reset,titleVisibility:.visible) {
            Button("Clear progress",role:.destructive) {
                UserDefaults.standard.removeObject(forKey:"board-1-\(game.sizes[game.index])")
            }
        }
    }
}
