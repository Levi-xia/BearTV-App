import ActivityKit
import Foundation

@available(iOS 16.1, *)
struct BearTvDownloadAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var progress: Double
    var activeCount: Int
    var completedCount: Int
    var title: String
    var detail: String
    var state: String
    var updatedAt: Date
  }

  var startedAt: Date
}
