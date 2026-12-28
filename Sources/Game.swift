import SwiftUI
import QuartzCore

struct Snake {
    let name: String
    let color: Color
    var path: [CGPoint]
    var angle = CGFloat.random(in: 0...(2 * .pi))
    var length: CGFloat = 60
    var alive = true
    var boosting = false
    var respawn = 0
    var target = Game.randomPoint(200)
    var head: CGPoint { path[0] }
    var segments: ArraySlice<CGPoint> { path.prefix(max(4, Int(length / 6))) }
}
struct Orb { var p: CGPoint; var r: CGFloat; var value: CGFloat }
struct Particle { var p: CGPoint; var v: CGVector; var life: CGFloat; var color: Color }
enum Phase { case menu, playing, over }

enum Difficulty: String, CaseIterable, Identifiable {
    case easy = "Easy", medium = "Medium", hard = "Hard"
    var id: String { rawValue }
    var bots: Int { self == .easy ? 9 : self == .medium ? 12 : 14 }
    var turn: CGFloat { self == .easy ? 0.07 : self == .medium ? 0.11 : 0.16 }
    var lookAhead: Int { self == .easy ? 2 : self == .medium ? 4 : 7 }
    var huntRange: CGFloat { self == .easy ? 0 : self == .medium ? 200 : 320 }
}

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let gold = Color(hex: 0xFFD166)
    static let navy = Color(hex: 0x0B2250)
}
func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
func wrap(_ a: CGFloat) -> CGFloat { atan2(sin(a), cos(a)) }
func ahead(_ p: CGPoint, _ a: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: p.x + cos(a) * d, y: p.y + sin(a) * d) }

final class Game: NSObject, ObservableObject {
    static let world = CGSize(width: 3600, height: 2400)
    static func randomPoint(_ m: CGFloat) -> CGPoint {
        CGPoint(x: .random(in: m...(world.width - m)), y: .random(in: m...(world.height - m)))
    }
    @Published var frame = 0
    @Published var phase = Phase.menu
    var snakes: [Snake] = []
    var orbs: [Orb] = []
    var particles: [Particle] = []
    var steer: CGFloat = 0
    var boosting = false
    private(set) var level = Difficulty.medium
    var best = UserDefaults.standard.integer(forKey: "best")
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var acc: CFTimeInterval = 0

    override init() {
        super.init()
        reset()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    func start() { reset(); boosting = false; phase = .playing }

    private func reset() {
        let names = ["VECTOR","RELAY","AXIOM","ORBIT","PILOT-7","GRID-9","ECHO","TRACE","PULSE","NODE-X","CIPHER","QUARTZ","DRIFT","HALO-2"]
        let colors: [UInt] = [0x5EEAD4, 0xF9A8D4, 0xA5B4FC, 0x86EFAC, 0xFDBA74, 0x7DD3FC, 0xD8B4FE]
        level = Difficulty(rawValue: UserDefaults.standard.string(forKey: "difficulty") ?? "") ?? .medium
        let player = UserDefaults.standard.string(forKey: "username") ?? ""
        snakes = [Snake(name: player.isEmpty ? "You" : player, color: .gold, path: [CGPoint(x: 1800, y: 1200)])]
        for (i, n) in names.prefix(level.bots).enumerated() {
            snakes.append(Snake(name: n, color: Color(hex: colors[i % colors.count]), path: [Game.randomPoint(300)]))
        }
        orbs = []; particles = []
        refill()
    }

    private func refill() {
        while orbs.count < 260 { orbs.append(Orb(p: Game.randomPoint(40), r: .random(in: 2.4...4.2), value: 1)) }
    }

    @objc private func tick(_ l: CADisplayLink) {
        acc += last == 0 ? 0 : min(0.1, l.timestamp - last)
        last = l.timestamp
        while acc >= 1.0 / 60 { acc -= 1.0 / 60; step() }
        frame += 1
    }

    private func step() {
        for i in particles.indices {
            particles[i].p.x += particles[i].v.dx
            particles[i].p.y += particles[i].v.dy
            particles[i].life -= 0.025
        }
        particles.removeAll { $0.life <= 0 }
        guard phase == .playing else { return }
        for i in snakes.indices {
            if snakes[i].alive { move(i) }
            else if i > 0 {
                snakes[i].respawn -= 1
                if snakes[i].respawn <= 0 {
                    snakes[i].path = [Game.randomPoint(300)]
                    snakes[i].length = 60
                    snakes[i].alive = true
                }
            }
        }
        eat()
        // your own body is safe: only other snakes can stop you
        for i in snakes.indices where snakes[i].alive {
            let h = snakes[i].head
            if snakes.indices.contains(where: { j in j != i && snakes[j].alive && snakes[j].segments.contains { distance(h, $0) < 10 } }) {
                kill(i)
            }
        }
    }

    private func move(_ i: Int) {
        if i == 0 {
            snakes[0].angle = steer   // instant turning
            snakes[0].boosting = boosting && snakes[0].length > 50
        } else {
            let turn = wrap(think(i) - snakes[i].angle)
            snakes[i].angle += max(-level.turn, min(level.turn, turn))
        }
        var s = snakes[i]
        let p = ahead(s.head, s.angle, s.boosting ? 4.94 : 2.6)
        s.path.insert(p, at: 0)
        if s.path.count > 700 { s.path.removeLast() }
        if s.boosting { s.length = max(50, s.length - 0.18) }
        snakes[i] = s
        if p.x < 0 || p.y < 0 || p.x > Game.world.width || p.y > Game.world.height { kill(i) }
    }

    private func think(_ i: Int) -> CGFloat {
        let s = snakes[i], head = s.head
        var goal: CGPoint?
        var hunting = false
        var near: [CGPoint] = []
        for (j, o) in snakes.enumerated() where j != i && o.alive {
            if goal == nil && s.length > 80 && distance(head, o.head) < level.huntRange {
                goal = ahead(o.head, o.angle, 90); hunting = true
            }
            near += o.segments.filter { distance(head, $0) < 140 }
            near += [15, 30, 45].map { ahead(o.head, o.angle, $0) }
        }
        if goal == nil {
            var top: CGFloat = 0
            for o in orbs {
                let d = distance(head, o.p)
                if d < 420 && o.value / (d + 40) > top { top = o.value / (d + 40); goal = o.p }
            }
        }
        if goal == nil && (distance(head, s.target) < 60 || Int.random(in: 0..<250) == 0) {
            snakes[i].target = Game.randomPoint(200)
        }
        let t = goal ?? snakes[i].target
        let want = atan2(t.y - head.y, t.x - head.x)
        var choice = want
        var lowest = CGFloat.infinity
        for off: CGFloat in [0, 0.35, -0.35, 0.7, -0.7, 1.1, -1.1, 1.6, -1.6, 2.2, -2.2, 3.14] {
            let a = want + off
            var cost = abs(off) + abs(wrap(a - s.angle)) * 0.3
            for step in 1...level.lookAhead {
                let d = CGFloat(step) * 18
                let p = ahead(head, a, d)
                if p.x < 30 || p.y < 30 || p.x > Game.world.width - 30 || p.y > Game.world.height - 30
                    || near.contains(where: { distance(p, $0) < 22 }) {
                    cost += 1000 / d
                    break
                }
            }
            if cost < lowest { lowest = cost; choice = a }
        }
        snakes[i].boosting = hunting && s.length > 90 && abs(wrap(choice - want)) < 0.4
        return choice
    }

    private func eat() {
        for i in snakes.indices where snakes[i].alive {
            let h = snakes[i].head
            orbs.removeAll { o in
                guard distance(h, o.p) < 10 + o.r else { return false }
                snakes[i].length += o.value * (i == 0 ? 4 : 3)
                if i == 0 { burst(o.p, .gold, 5) }
                return true
            }
        }
        refill()
    }

    private func burst(_ p: CGPoint, _ color: Color, _ n: Int) {
        for _ in 0..<n {
            let a = CGFloat.random(in: 0...(2 * .pi)), v = CGFloat.random(in: 0.6...3.5)
            particles.append(Particle(p: p, v: CGVector(dx: cos(a) * v, dy: sin(a) * v), life: 1, color: color))
        }
    }

    private func kill(_ i: Int) {
        snakes[i].alive = false
        snakes[i].respawn = 108
        for (k, p) in snakes[i].segments.enumerated() where k % 2 == 0 {
            orbs.append(Orb(p: p, r: .random(in: 3...5), value: 2))
        }
        if orbs.count > 420 { orbs.removeFirst(orbs.count - 420) }
        burst(snakes[i].head, snakes[i].color, 40)
        if i == 0 {
            phase = .over
            best = max(best, Int(snakes[0].length))
            UserDefaults.standard.set(best, forKey: "best")
        }
    }
}
