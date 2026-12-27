import SwiftUI
import UIKit

@main
struct Logihedron: App {
    @StateObject private var game=GameSession()
    init() {
        GlideComponent.registerComponent()
        GlideSystem.registerSystem()
    }

    var body: some Scene {
        WindowGroup(id:"home") {
            Lobby(game:game)
        }
        .windowResizability(.contentSize)
        ImmersiveSpace(id:"puzzle") {
            PuzzleSpace(game: game)
        }
        .immersionStyle(selection:.constant(.full),in:.full)
    }
}

@MainActor final class GameSession: ObservableObject {
    @Published var running=false
    @Published var reset=false
    @Published var error:String?
    @Published var index=0
    @Published var glideMode: GlideMode = .realityKit
    @Published var glideReport: String?
    @Published private(set) var copied = false
    private var copyReset: Task<Void, Never>?
    let sizes=[642,1002,1442]

    func copyGlide(_ report: String) {
        UIPasteboard.general.string = report
        copied = true
        copyReset?.cancel()
        copyReset = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }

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
                Text("Glide")
                Picker("Glide", selection: $game.glideMode) {
                    ForEach(GlideMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.pickerStyle(.segmented).labelsHidden()
            }
            Text("Drag to turn the shell. Pinch to catch it. When all the edges glow mint, pinch to finish. Press the Digital Crown to leave early. Progress saves automatically.")
                .font(.callout).foregroundStyle(.secondary)
            if let report = game.glideReport {
                Button {
                    game.copyGlide(report)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Last glide").font(.callout.bold())
                            Spacer()
                            Label(game.copied ? "Copied" : "Copy",
                                  systemImage: game.copied ? "checkmark" : "doc.on.doc")
                                .font(.callout).foregroundStyle(.mint)
                        }
                        Text(verbatim: report)
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 20))
                .accessibilityLabel(game.copied ? "Glide report copied" : "Copy last glide report")
                .accessibilityValue(Text(verbatim: report))
            }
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
