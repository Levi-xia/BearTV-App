import ActivityKit
import SwiftUI
import WidgetKit

@main
struct BearTVWidgetsBundle: WidgetBundle {
  @WidgetBundleBuilder
  var body: some Widget {
    if #available(iOS 16.1, *) {
      BearTvDownloadLiveActivity()
    }
  }
}

@available(iOS 16.1, *)
struct BearTvDownloadLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: BearTvDownloadAttributes.self) { context in
      HStack(spacing: 12) {
        ZStack {
          Circle()
            .stroke(Color.white.opacity(0.16), lineWidth: 4)
          Circle()
            .trim(from: 0, to: max(0.02, context.state.progress))
            .stroke(
              Color(red: 0.32, green: 0.75, blue: 0.98),
              style: StrokeStyle(lineWidth: 4, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
          Image(systemName: "arrow.down")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
        }
        .frame(width: 34, height: 34)

        VStack(alignment: .leading, spacing: 3) {
          Text(context.state.title)
            .font(.system(size: 14, weight: .bold))
            .lineLimit(1)
          Text(context.state.detail)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        Text("\(Int((context.state.progress * 100).rounded()))%")
          .font(.system(size: 16, weight: .heavy, design: .rounded))
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .activityBackgroundTint(Color(red: 0.055, green: 0.075, blue: 0.12))
      .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(Color(red: 0.32, green: 0.75, blue: 0.98))
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 2) {
            Text(context.state.title)
              .font(.system(size: 14, weight: .bold))
              .lineLimit(1)
            Text(context.state.detail)
              .font(.system(size: 11))
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          Text("\(Int((context.state.progress * 100).rounded()))%")
            .font(.system(size: 17, weight: .heavy, design: .rounded))
        }
        DynamicIslandExpandedRegion(.bottom) {
          ProgressView(value: context.state.progress)
            .tint(Color(red: 0.32, green: 0.75, blue: 0.98))
        }
      } compactLeading: {
        Image(systemName: "arrow.down")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(Color(red: 0.32, green: 0.75, blue: 0.98))
      } compactTrailing: {
        Text("\(Int((context.state.progress * 100).rounded()))%")
          .font(.system(size: 12, weight: .bold, design: .rounded))
          .monospacedDigit()
      } minimal: {
        ProgressView(value: context.state.progress)
          .progressViewStyle(.circular)
          .tint(Color(red: 0.32, green: 0.75, blue: 0.98))
      }
      .keylineTint(Color(red: 0.32, green: 0.75, blue: 0.98))
    }
  }
}
