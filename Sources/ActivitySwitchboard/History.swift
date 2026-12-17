import SwiftUI

/// The last hour of CPU and memory, one point a minute: the average and the peak of that minute.
/// It survives the restart after the panel closes (see AppDelegate.scheduleRestart).
final class History {
    struct Point { var average: Double; var peak: Double }
    static let minutes = 60
    private(set) var cpu: [Point?] = Array(repeating: nil, count: minutes)
    private(set) var memory: [Point?] = Array(repeating: nil, count: minutes)
    private var minute = Int(Date().timeIntervalSince1970 / 60)
    private var sum = (cpu: 0.0, memory: 0.0, count: 0.0), peak = (cpu: 0.0, memory: 0.0)
    private static let key = "ACTIVITY_SWITCHBOARD_HISTORY"

    init() {
        guard let s = ProcessInfo.processInfo.environment[Self.key] else { return }
        let parts = s.split(separator: ";", omittingEmptySubsequences: false)
        guard parts.count == 3, let m = Int(parts[0]) else { return }
        func decode(_ p: Substring) -> [Point?] {
            p.split(separator: ",", omittingEmptySubsequences: false).map { v in
                let a = v.split(separator: "/").compactMap { Double($0) }
                return a.count == 2 ? Point(average: a[0], peak: a[1]) : nil
            }
        }
        let c = decode(parts[1]), r = decode(parts[2])
        guard c.count == Self.minutes, r.count == Self.minutes else { return }
        cpu = c; memory = r; minute = m
        advance(to: Int(Date().timeIntervalSince1970 / 60))
    }

    func saved() -> [String: String] {
        close()
        func encode(_ a: [Point?]) -> String { a.map { $0.map { "\(Int($0.average.rounded()))/\(Int($0.peak.rounded()))" } ?? "" }.joined(separator: ",") }
        return [Self.key: "\(minute);\(encode(cpu));\(encode(memory))"]
    }

    func add(cpu c: Double, memory r: Double) {
        advance(to: Int(Date().timeIntervalSince1970 / 60))
        sum.cpu += c; sum.memory += r; sum.count += 1
        peak.cpu = max(peak.cpu, c); peak.memory = max(peak.memory, r)
        close()
    }

    /// Writes the current minute into the last point.
    private func close() {
        guard sum.count > 0 else { return }
        cpu[Self.minutes - 1] = Point(average: sum.cpu / sum.count, peak: peak.cpu)
        memory[Self.minutes - 1] = Point(average: sum.memory / sum.count, peak: peak.memory)
    }

    private func advance(to now: Int) {
        let gap = now - minute
        guard gap > 0 else { return }
        let n = min(gap, Self.minutes)
        cpu = Array(cpu.dropFirst(n)) + Array(repeating: nil, count: n)
        memory = Array(memory.dropFirst(n)) + Array(repeating: nil, count: n)
        minute = now
        sum = (0, 0, 0); peak = (0, 0)
    }

    /// Sample data for screenshots.
    func fillDemo() {
        cpu = (0..<Self.minutes).map { i in
            let x = Double(i), a = 18 + 10 * sin(x / 7) + (i > 38 && i < 45 ? 38 : 0)
            return Point(average: a, peak: min(100, a + 9 + 6 * abs(sin(x * 1.7))))
        }
        memory = (0..<Self.minutes).map { i in
            let a = 55 + Double(i) * 0.12 + 3 * sin(Double(i) / 9) + (i > 38 ? 4 : 0)
            return Point(average: a, peak: a + 1.5)
        }
    }
}

/// The last hour under the rings: the line is the average of each minute and the shaded area reaches its peak.
struct HistoryChart: View {
    let title: String
    let points: [History.Point?]
    let color: Color

    var body: some View {
        let peak = points.enumerated().compactMap { p in p.element.map { (p.offset, $0.peak) } }.max { $0.1 < $1.1 }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                if let peak {
                    let ago = History.minutes - 1 - peak.0
                    Text(L("Peak %@ · %@", percentText(peak.1), ago == 0 ? L("now") : L("%d min ago", ago)))
                        .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Palette.sub)
                }
            }
            GeometryReader { plot($0.size) }
            .frame(height: 64)
            HStack {
                Text(L("%d min ago", History.minutes))
                Spacer()
                Text(L("now"))
            }
            .font(.system(size: 9.5)).foregroundStyle(Palette.sub)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.card))
    }

    private func plot(_ size: CGSize) -> some View {
        let w = size.width, h = size.height, step = w / Double(History.minutes - 1)
        func y(_ v: Double) -> Double { h - min(100, max(0, v)) / 100 * h }
        return ZStack {
            ForEach([25.0, 50, 75], id: \.self) { v in
                Path { $0.move(to: CGPoint(x: 0, y: y(v))); $0.addLine(to: CGPoint(x: w, y: y(v))) }
                    .stroke(Palette.track, style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
            }
            ForEach(runs, id: \.lowerBound) { r in
                Path { p in
                    p.move(to: CGPoint(x: Double(r.lowerBound) * step, y: h))
                    for i in r { p.addLine(to: CGPoint(x: Double(i) * step, y: y(points[i]!.peak))) }
                    p.addLine(to: CGPoint(x: Double(r.upperBound) * step, y: h))
                    p.closeSubpath()
                }
                .fill(color.opacity(0.22))
                Path { p in
                    p.move(to: CGPoint(x: Double(r.lowerBound) * step, y: y(points[r.lowerBound]!.average)))
                    for i in r { p.addLine(to: CGPoint(x: Double(i) * step, y: y(points[i]!.average))) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            }
        }
    }

    /// Stretches of minutes with data: the app may have been closed in between.
    private var runs: [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = [], start: Int?
        for i in 0...points.count {
            let has = i < points.count && points[i] != nil
            if has, start == nil { start = i }
            if !has, let s = start { out.append(s...(i - 1)); start = nil }
        }
        return out
    }
}
