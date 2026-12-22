import SwiftUI

struct DownloadedVideosScreen: View {
  @Bindable var model: DownloadedVideosModel
  let thumbnailStore: (any ExerciseThumbnailStore)?

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var confirmingRemoveAll = false

  private let thumbnailSide: CGFloat = 44

  var body: some View {
    Form {
      storageHeroSection
      videosSection
      if !model.items.isEmpty {
        removeAllSection
      }
    }
    .scrollContentBackground(.hidden)
    .background(OneSetColors.background)
    .navigationTitle("Downloaded videos")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .tabBar)
    .accessibilityIdentifier("downloadedVideos.screen")
    .task { await model.load() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        Task { await model.load() }
      }
    }
    .alert("Remove all downloaded videos?", isPresented: $confirmingRemoveAll) {
      Button("Remove all", role: .destructive) {
        Task { await model.removeAll() }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "Downloaded exercise videos will be removed from this device. "
          + "They’ll download again automatically when you open a workout."
      )
    }
    .alert("Couldn’t remove videos", isPresented: $model.removalErrorPresented) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(model.removalErrorMessage)
    }
  }

  private var storageHeroSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(model.formattedTotalSpace)
            .font(OneSetTypography.metricLarge)
            .foregroundStyle(OneSetColors.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)

          Text("of \(model.formattedByteLimit)")
            .font(OneSetTypography.label)
            .foregroundStyle(OneSetColors.textSecondary)

          Spacer(minLength: 8)

          Text(model.videoCountLabel)
            .font(OneSetTypography.label)
            .foregroundStyle(OneSetColors.textSecondary)
            .monospacedDigit()
        }

        storageBar
      }
      .padding(.vertical, 6)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        "\(model.formattedTotalSpace) of \(model.formattedByteLimit) used, \(model.videoCountLabel)"
      )
      .accessibilityIdentifier("downloadedVideos.summary")
    } footer: {
      Text(
        "Exercise videos download automatically when you open a workout. "
          + "Older videos are removed automatically once storage reaches \(model.formattedByteLimit)."
      )
    }
    .listRowBackground(OneSetColors.surface)
  }

  private var storageBar: some View {
    GeometryReader { proxy in
      let width = max(proxy.size.width, 0)
      let fillWidth = model.usageFraction > 0 ? max(width * model.usageFraction, 6) : 0
      ZStack(alignment: .leading) {
        Capsule()
          .fill(OneSetColors.surfaceRaised)
        Capsule()
          .fill(OneSetColors.accent)
          .frame(width: min(fillWidth, width))
          .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: model.usageFraction)
      }
    }
    .frame(height: 8)
    .accessibilityHidden(true)
  }

  @ViewBuilder
  private var videosSection: some View {
    if model.isLoaded && model.items.isEmpty {
      Section {
        Text("No downloaded videos")
          .font(OneSetTypography.body)
          .foregroundStyle(OneSetColors.textSecondary)
          .accessibilityIdentifier("downloadedVideos.empty")
      }
      .listRowBackground(OneSetColors.surface)
    } else if !model.items.isEmpty {
      Section {
        ForEach(model.items) { item in
          row(for: item)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
              Button(role: .destructive) {
                Task { await model.remove(item) }
              } label: {
                Label("Remove", systemImage: "trash")
              }
              .accessibilityIdentifier("downloadedVideos.remove.\(item.id)")
            }
        }
      } header: {
        Text("Videos")
      }
      .listRowBackground(OneSetColors.surface)
    }
  }

  private func row(for item: DownloadedVideoItem) -> some View {
    HStack(spacing: 12) {
      ExerciseThumbnailImage(thumbnailKey: item.thumbnailKey, store: thumbnailStore)
        .frame(width: thumbnailSide, height: thumbnailSide)
        .clipShape(RoundedRectangle(cornerRadius: 8))

      Text(item.exerciseName)
        .font(OneSetTypography.body)
        .foregroundStyle(OneSetColors.textPrimary)
        .lineLimit(2)

      Spacer(minLength: 12)

      Text(item.formattedSize)
        .font(OneSetTypography.label)
        .foregroundStyle(OneSetColors.textSecondary)
        .monospacedDigit()
    }
    .padding(.vertical, 2)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("downloadedVideos.row.\(item.id)")
  }

  private var removeAllSection: some View {
    Section {
      Button(role: .destructive) {
        confirmingRemoveAll = true
      } label: {
        HStack {
          Text("Remove all downloaded videos")
          if model.isRemovingAll {
            Spacer()
            ProgressView()
          }
        }
      }
      .disabled(model.isRemovingAll)
      .accessibilityIdentifier("downloadedVideos.removeAll")
    }
    .listRowBackground(OneSetColors.surface)
  }
}
