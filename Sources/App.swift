import SwiftUI

@main
struct NodeChainApp: App {
    var body: some Scene {
        WindowGroup { GameView().preferredColorScheme(.dark).statusBarHidden() }
    }
}

struct GameView: View {
    @StateObject private var game = Game()
    @GestureState private var stick: (start: CGPoint, now: CGPoint)? = nil
    @GestureState private var pressing = false
    @AppStorage("username") private var username = ""
    @AppStorage("difficulty") private var difficulty = Difficulty.medium.rawValue
    @State private var draft = ""
    @State private var showSettings = false

    var body: some View {
        ZStack {
            Canvas { ctx, size in draw(&ctx, size, frame: game.frame) }
                .ignoresSafeArea()
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($stick) { v, state, _ in state = (v.startLocation, v.location) }
                    .onChanged { v in
                        if hypot(v.translation.width, v.translation.height) > 8 {
                            game.steer = atan2(v.translation.height, v.translation.width)
                        }
                    })
            if let s = stick, game.phase == .playing {
                let a = atan2(s.now.y - s.start.y, s.now.x - s.start.x)
                let d = min(42, distance(s.start, s.now))
                ZStack {
                    Circle().stroke(.white.opacity(0.35), lineWidth: 2).frame(width: 120, height: 120)
                    Circle().fill(.white.opacity(0.8)).frame(width: 50, height: 50)
                        .offset(x: cos(a) * d, y: sin(a) * d)
                }
                .position(s.start)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
            if game.phase == .playing { hud }
            else if username.isEmpty { namePrompt }
            else { menu }
        }
        .onChange(of: pressing) { game.boosting = $0 }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    private var hud: some View {
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading) {
                    Text("Length \(Int(game.snakes[0].length))").font(.title2.bold()).foregroundColor(.gold)
                    Text("Best \(game.best)").font(.footnote)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 2) {
                    let ranked = game.snakes.sorted { $0.length > $1.length }
                    ForEach(Array(ranked.enumerated()).filter { $0.offset < 5 || $0.element.color == .gold }, id: \.offset) { i, s in
                        HStack {
                            Text("\(i + 1). \(s.name)").lineLimit(1)
                            Spacer()
                            Text("\(Int(s.length))")
                        }
                        .foregroundColor(s.color == .gold ? .gold : .white)
                    }
                }
                .font(.caption.monospaced())
                .padding(10)
                .frame(width: 160)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .allowsHitTesting(false)
            Spacer()
            HStack {
                Spacer()
                Text("BOOST").font(.caption.bold())
                    .frame(width: 84, height: 84)
                    .background(pressing ? Color.gold.opacity(0.7) : Color.white.opacity(0.18), in: Circle())
                    .gesture(DragGesture(minimumDistance: 0).updating($pressing) { _, state, _ in state = true })
            }
        }
        .padding()
    }

    private var cleanDraft: String { String(draft.trimmingCharacters(in: .whitespaces).prefix(12)) }

    private var namePrompt: some View {
        VStack(spacing: 12) {
            Text("Choose your username").font(.title2.bold())
            TextField("Username", text: $draft)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .frame(width: 240)
                .onSubmit { username = cleanDraft }
            Button("Save") { username = cleanDraft }
                .buttonStyle(.borderedProminent)
                .disabled(cleanDraft.isEmpty)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private var menu: some View {
        VStack(spacing: 14) {
            Text(game.phase == .over ? "Crashed" : "Node Chain").font(.largeTitle.bold())
            Text(game.phase == .over ? "Length reached: \(Int(game.snakes[0].length))" : "Hi \(username). Drag to steer, hold Boost to speed up.")
            Text("Difficulty: \(difficulty)").font(.footnote)
            Button(game.phase == .over ? "Retry" : "Play") { game.start() }
                .font(.headline)
                .foregroundColor(.navy)
                .padding(.horizontal, 60).padding(.vertical, 14)
                .background(Color.gold, in: Capsule())
            Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape.fill") }
                .foregroundColor(.white)
        }
        .padding(32)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, frame: Int) {
        func circle(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
        let all = CGRect(origin: .zero, size: size)
        ctx.fill(Path(all), with: .color(.navy))
        let head = game.snakes[0].head
        var c = ctx
        c.translateBy(x: size.width / 2 - head.x, y: size.height / 2 - head.y)
        let view = CGRect(x: head.x - size.width / 2 - 30, y: head.y - size.height / 2 - 30, width: size.width + 60, height: size.height + 60)

        var grid = Path()
        for x in stride(from: floor(view.minX / 42) * 42, to: view.maxX, by: 42) {
            grid.move(to: CGPoint(x: x, y: view.minY)); grid.addLine(to: CGPoint(x: x, y: view.maxY))
        }
        for y in stride(from: floor(view.minY / 42) * 42, to: view.maxY, by: 42) {
            grid.move(to: CGPoint(x: view.minX, y: y)); grid.addLine(to: CGPoint(x: view.maxX, y: y))
        }
        c.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 1)
        c.stroke(Path(CGRect(origin: .zero, size: Game.world)), with: .color(.red), style: StrokeStyle(lineWidth: 4, dash: [14, 10]))

        for o in game.orbs where view.contains(o.p) {
            let color = o.value > 1 ? Color.gold : Color(hex: 0x7DD3FC)
            c.fill(circle(o.p, o.r * 2.8), with: .color(color.opacity(0.18)))
            c.fill(circle(o.p, o.r), with: .color(color))
        }
        for s in game.snakes.reversed() where s.alive {
            let points = Array(s.segments)
            var line = Path()
            line.addLines(points)
            let round = StrokeStyle(lineWidth: s.boosting ? 26 : 19, lineCap: .round, lineJoin: .round)
            c.stroke(line, with: .color(s.color.opacity(s.boosting ? 0.45 : 0.2)), style: round)
            c.stroke(line, with: .color(s.color), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            for k in stride(from: 5, to: points.count, by: 5) {
                c.fill(circle(points[k], 7), with: .color(s.color))
                c.fill(circle(points[k], 3), with: .color(.navy))
            }
            c.fill(circle(s.head, 10), with: .color(s.color))
            for side: CGFloat in [-0.7, 0.7] {
                let eye = ahead(s.head, s.angle + side, 5.5)
                c.fill(circle(eye, 3.2), with: .color(.white))
                c.fill(circle(ahead(eye, s.angle, 1), 1.6), with: .color(.navy))
            }
            c.draw(Text(s.name).font(.caption2).foregroundColor(.white), at: CGPoint(x: s.head.x, y: s.head.y - 20))
        }
        for p in game.particles { c.fill(circle(p.p, 3 * p.life + 0.5), with: .color(p.color.opacity(p.life))) }

        guard game.phase == .playing else { return }
        let map = CGRect(x: size.width / 2 - 60, y: size.height - 96, width: 120, height: 80)
        ctx.fill(Path(map), with: .color(.black.opacity(0.35)))
        for (i, s) in game.snakes.enumerated() where s.alive {
            let p = CGPoint(x: map.minX + s.head.x / Game.world.width * map.width, y: map.minY + s.head.y / Game.world.height * map.height)
            ctx.fill(circle(p, i == 0 ? 3.5 : 2), with: .color(s.color))
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("username") private var username = ""
    @AppStorage("difficulty") private var difficulty = Difficulty.medium.rawValue
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Username") {
                    TextField("Username", text: $name).autocorrectionDisabled()
                }
                Section("Bot difficulty") {
                    Picker("Difficulty", selection: $difficulty) {
                        ForEach(Difficulty.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                Button("Done") {
                    let clean = String(name.trimmingCharacters(in: .whitespaces).prefix(12))
                    if !clean.isEmpty { username = clean }
                    dismiss()
                }
            }
        }
        .onAppear { name = username }
    }
}
