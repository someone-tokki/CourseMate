import CoreGraphics
import Foundation

/// A dated slice keeps its original instance for editing and for displaying real times.
public struct TimetableWeek {
    struct Slice {
        let item: ScheduledCourseInstance
        let start: Int
        let end: Int
    }

    let columns: [[Slice]]
    public let firstHour: Int
    public let lastHour: Int
    public var isEmpty: Bool { columns.allSatisfy(\.isEmpty) }

    public init(days: [Date], instances: [ScheduledCourseInstance], hours: ClosedRange<Int>, calendar: Calendar) {
        let columns = days.map { date -> [Slice] in
            guard let day = calendar.dateInterval(of: .day, for: date) else { return [] }
            func minute(_ date: Date) -> Int {
                let parts = calendar.dateComponents([.hour, .minute], from: date)
                return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
            return instances.compactMap { item -> Slice? in
                guard item.startDate < day.end, item.endDate > day.start else { return nil }
                if CourseSchedule.isPointEvent(item), item.startDate < day.start { return nil }
                let start = item.startDate <= day.start ? 0 : minute(item.startDate)
                let end = item.endDate >= day.end ? 1440 : minute(item.endDate)
                return Slice(item: item, start: start, end: max(start + 1, end))
            }
        }
        self.columns = columns
        let slices = columns.joined()
        firstHour = min(hours.lowerBound, (slices.map(\.start).min() ?? 1440) / 60)
        lastHour = max(hours.upperBound, ((slices.map(\.end).max() ?? 0) + 59) / 60)
    }

    public struct Block: Identifiable {
        public let column: Int
        public let items: [ScheduledCourseInstance]
        public let frame: CGRect
        public var id: String { "\(column)-\(items[0].id)" }
    }

    /// Assign lanes using final pixel extents, including the minimum height and bottom clamp.
    public func blocks(dayWidth: CGFloat, hourHeight: CGFloat) -> [Block] {
        let height = CGFloat(lastHour - firstHour) * hourHeight
        let margin: CGFloat = dayWidth >= 52 ? 4 : 2
        let gap: CGFloat = 3
        var result: [Block] = []
        for (column, slices) in columns.enumerated() {
            let x = dayWidth * CGFloat(column) + margin
            let width = dayWidth - 2 * margin
            let rectangles = slices.map { slice -> (item: ScheduledCourseInstance, frame: CGRect) in
                let h = min(height, max(44, CGFloat(slice.end - slice.start) * hourHeight / 60 - 4))
                let y = min(height - h, CGFloat(slice.start - firstHour * 60) * hourHeight / 60 + 2)
                return (slice.item, CGRect(x: x, y: y, width: width, height: h))
            }.sorted(by: {
                if $0.frame.minY != $1.frame.minY { return $0.frame.minY < $1.frame.minY }
                if $0.item.startDate != $1.item.startDate { return $0.item.startDate < $1.item.startDate }
                return $0.item.id < $1.item.id
            })

            var start = 0
            while start < rectangles.count {
                var end = start
                var bottom = rectangles[start].frame.maxY
                var lanes: [CGFloat] = []
                var assignments: [Int] = []
                while end < rectangles.count, rectangles[end].frame.minY < bottom {
                    let frame = rectangles[end].frame
                    let lane = lanes.firstIndex(where: { $0 <= frame.minY }) ?? lanes.count
                    if lane == lanes.count { lanes.append(frame.maxY) } else { lanes[lane] = frame.maxY }
                    assignments.append(lane)
                    bottom = max(bottom, frame.maxY)
                    end += 1
                }
                let laneWidth = (width - CGFloat(lanes.count - 1) * gap) / CGFloat(lanes.count)
                if lanes.count > 1 && laneWidth < 44 {
                    let y = rectangles[start].frame.minY
                    let frame = CGRect(x: x, y: y, width: width, height: bottom - y)
                    result.append(Block(column: column, items: rectangles[start..<end].map(\.item), frame: frame))
                } else {
                    for i in start..<end {
                        var frame = rectangles[i].frame
                        frame.size.width = laneWidth
                        frame.origin.x += CGFloat(assignments[i - start]) * (laneWidth + gap)
                        result.append(Block(column: column, items: [rectangles[i].item], frame: frame))
                    }
                }
                start = end
            }
        }
        return result
    }
}
