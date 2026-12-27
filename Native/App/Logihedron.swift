import SwiftUI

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
    @Published var momentum = true
    @Published var glideReport: String?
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
            Toggle("Glide after a flick", isOn: $game.momentum)
            Text("Drag to turn the shell. Pinch to catch it. When all the edges glow mint, pinch to finish. Press the Digital Crown to leave early. Progress saves automatically.")
                .font(.callout).foregroundStyle(.secondary)
            if let report = game.glideReport {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last glide").font(.callout.bold())
                    Text(report).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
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
