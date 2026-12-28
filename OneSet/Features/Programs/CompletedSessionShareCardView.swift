import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CompletedSessionShareImage: Transferable, Sendable {
  let pngData: Data
  let fileName: String

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .png) { item in
      item.pngData
    }
    .suggestedFileName { $0.fileName }
  }

  @MainActor
  static func render(summary: CompletedSessionSummary) -> (shareImage: CompletedSessionShareImage, preview: Image)? {
    let renderer = ImageRenderer(content: CompletedSessionShareCardView(summary: summary))
    renderer.scale = 3.0
    renderer.proposedSize = ProposedViewSize(width: 360, height: 450)
    guard let uiImage = renderer.uiImage, let data = uiImage.pngData() else {
      return nil
    }
    let slug = summary.workoutName
      .lowercased()
      .split { !$0.isLetter && !$0.isNumber }
      .joined(separator: "-")
    let fileName = slug.isEmpty ? "oneset-workout.png" : "oneset-\(slug).png"
    return (
      shareImage: CompletedSessionShareImage(pngData: data, fileName: fileName),
      preview: Image(uiImage: uiImage)
    )
  }
}

struct CompletedSessionShareCardView: View {
  let summary: CompletedSessionSummary

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 36 / 255, green: 36 / 255, blue: 36 / 255),
          Color(red: 22 / 255, green: 22 / 255, blue: 22 / 255)
        ],
        startPoint: .top,
        endPoint: .bottom
      )

      RadialGradient(
        colors: [OneSetColors.accent.opacity(0.18), .clear],
        center: UnitPoint(x: 0.5, y: 0.04),
        startRadius: 16,
        endRadius: 260
      )

      RoundedRectangle(cornerRadius: 14)
        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        .padding(14)

      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .center) {
          OneSetBrandMark()
            .scaleEffect(0.72, anchor: .leading)
          Spacer(minLength: 8)
          Text(summary.shareDateText)
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(OneSetColors.textSecondary)
        }

        Spacer(minLength: 16)

        VStack(alignment: .leading, spacing: 18) {
          VStack(alignment: .leading, spacing: 4) {
            Text(summary.programName.uppercased())
              .font(.system(size: 12, weight: .semibold))
              .tracking(1.1)
              .foregroundStyle(OneSetColors.textSecondary)
              .lineLimit(1)
            Text(summary.workoutName.uppercased())
              .font(OneSetTypography.display)
              .foregroundStyle(OneSetColors.textPrimary)
              .lineLimit(2)
              .minimumScaleFactor(0.75)
          }

          VStack(alignment: .leading, spacing: 4) {
            Text("TOTAL VOLUME")
              .font(.system(size: 11, weight: .semibold))
              .tracking(1.4)
              .foregroundStyle(OneSetColors.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              Text(summary.formattedTotalVolume)
                .font(OneSetTypography.metricHero)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
              Text(summary.weightUnit.rawValue)
                .font(OneSetTypography.metric)
                .foregroundStyle(OneSetColors.textSecondary)
            }
          }

          if summary.personalRecordCount > 0 {
            HStack(spacing: 6) {
              Image(systemName: "trophy.fill")
                .font(.system(size: 12, weight: .bold))
              Text(summary.sharePRBadgeText)
                .font(.system(size: 12, weight: .bold))
                .tracking(0.9)
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(OneSetColors.accent, in: RoundedRectangle(cornerRadius: 6))
          }
        }

        Spacer(minLength: 16)

        Rectangle()
          .fill(Color.white.opacity(0.12))
          .frame(height: 1)
          .padding(.bottom, 14)

        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text("DURATION")
              .font(.system(size: 10, weight: .semibold))
              .tracking(1.0)
              .foregroundStyle(OneSetColors.textTertiary)
            Text(summary.formattedDuration)
              .font(OneSetTypography.metric)
              .foregroundStyle(OneSetColors.textPrimary)
          }
          Spacer()
          VStack(alignment: .trailing, spacing: 2) {
            Text("EXERCISES")
              .font(.system(size: 10, weight: .semibold))
              .tracking(1.0)
              .foregroundStyle(OneSetColors.textTertiary)
            Text(summary.formattedCompletedExercises)
              .font(OneSetTypography.metric)
              .foregroundStyle(OneSetColors.textPrimary)
          }
        }
      }
      .padding(.horizontal, 28)
      .padding(.vertical, 30)
    }
    .frame(width: 360, height: 450)
    .background(OneSetColors.background)
  }
}
