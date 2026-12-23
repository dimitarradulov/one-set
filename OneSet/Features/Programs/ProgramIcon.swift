import SwiftUI

/// Program identity artwork using Variant 2 (Hardcore Stencil Emblem) inside a 44 pt chamfered tile.
struct ProgramIcon: View {
  let programID: TrainingProgram.ID
  let isSelected: Bool

  private static let darkTile = Color(red: 24 / 255, green: 24 / 255, blue: 24 / 255)
  private static let darkInk = Color(red: 20 / 255, green: 20 / 255, blue: 20 / 255)
  private static let selectedBorder = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)

  var body: some View {
    let artwork = StencilArtwork.make(for: programID)
    let tileFill = isSelected ? OneSetColors.accent : Self.darkTile
    let borderColor = isSelected ? Self.selectedBorder : OneSetColors.border
    let foregroundColor = isSelected ? Self.darkInk : OneSetColors.textPrimary
    let cutoutColor = isSelected ? OneSetColors.accent : Self.darkTile
    let accentColor = isSelected ? Self.darkInk : OneSetColors.accent

    ZStack {
      ChamferedRect(chamfer: 6)
        .fill(tileFill)
      ChamferedRect(chamfer: 6)
        .strokeBorder(borderColor, lineWidth: 1)

      ZStack {
        ScaledPathShape(source: artwork.foreground)
          .fill(foregroundColor)
        ScaledPathShape(source: artwork.cutout)
          .fill(cutoutColor)
        ScaledPathShape(source: artwork.accent)
          .fill(accentColor)
      }
      .frame(width: 28, height: 28)
    }
    .frame(width: 44, height: 44)
  }
}

private struct ChamferedRect: InsettableShape {
  let chamfer: CGFloat
  var insetAmount: CGFloat = 0

  func inset(by amount: CGFloat) -> some InsettableShape {
    var copy = self
    copy.insetAmount += amount
    return copy
  }

  func path(in rect: CGRect) -> Path {
    let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
    let cut = max(0, min(chamfer - insetAmount * 0.4, min(box.width, box.height) / 2))
    var path = Path()
    path.move(to: CGPoint(x: box.minX + cut, y: box.minY))
    path.addLine(to: CGPoint(x: box.maxX - cut, y: box.minY))
    path.addLine(to: CGPoint(x: box.maxX, y: box.minY + cut))
    path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - cut))
    path.addLine(to: CGPoint(x: box.maxX - cut, y: box.maxY))
    path.addLine(to: CGPoint(x: box.minX + cut, y: box.maxY))
    path.addLine(to: CGPoint(x: box.minX, y: box.maxY - cut))
    path.addLine(to: CGPoint(x: box.minX, y: box.minY + cut))
    path.closeSubpath()
    return path
  }
}

private struct ScaledPathShape: Shape {
  let source: Path

  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width, rect.height) / 32
    return source.applying(CGAffineTransform(
      a: scale, b: 0, c: 0, d: scale,
      tx: rect.midX - 16 * scale,
      ty: rect.midY - 16 * scale
    ))
  }
}

private struct StencilArtwork {
  var foreground = Path()
  var cutout = Path()
  var accent = Path()

  private static let builders: [TrainingProgram.ID: @Sendable () -> StencilArtwork] = [
    "upper-lower": upperLower,
    "push-pull-legs": pushPullLegs,
    "bro-split": broSplit,
    "minimalist-full-body": minimalistFullBody,
    "v-taper": vTaper,
    "powerhouse": powerhouse,
    "classic-physique": classicPhysique,
    "free-weight-full-body": freeWeightFullBody,
    "machine-full-body": machineFullBody,
    "hit-upper-lower-rotation": hitUpperLowerRotation,
    "heavy-upper-mass": heavyUpperMass
  ]

  static func make(for programID: TrainingProgram.ID) -> StencilArtwork {
    (builders[programID] ?? fullBody)()
  }

  private static func fullBody() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([(16, 3), (28, 16), (16, 29), (4, 16)], to: &art.foreground)
    addPolygon([(16, 8), (23, 16), (16, 24), (9, 16)], to: &art.cutout)
    art.accent.addRect(CGRect(x: 6, y: 14.2, width: 20, height: 3.6))
    art.accent.addRect(CGRect(x: 14.2, y: 9.5, width: 3.6, height: 13))
    return art
  }

  private static func upperLower() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([(5, 14), (16, 4), (27, 14), (22, 14), (16, 8.8), (10, 14)], to: &art.foreground)
    addPolygon([(5, 18), (16, 28), (27, 18), (22, 18), (16, 23.2), (10, 18)], to: &art.foreground)
    art.accent.addRect(CGRect(x: 5, y: 14.8, width: 22, height: 2.4))
    return art
  }

  private static func pushPullLegs() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([(16, 4), (27, 24), (5, 24)], to: &art.foreground)
    addPolygon([(16, 10.5), (21.8, 21), (10.2, 21)], to: &art.cutout)
    art.cutout.addRect(CGRect(x: 14.9, y: 3, width: 2.2, height: 24))
    addPolygon([(3.5, 23.0), (25.5, 11.0), (26.5, 13.0), (4.5, 25.0)], to: &art.cutout)
    art.accent.addEllipse(in: CGRect(x: 13.6, y: 15.1, width: 4.8, height: 4.8))
    return art
  }

  private static func broSplit() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([(4, 25), (7.2, 11), (10.2, 11), (7, 25)], to: &art.foreground)
    addPolygon([(9.2, 25), (12.4, 9), (15.4, 9), (12.2, 25)], to: &art.foreground)
    addPolygon([(14.4, 25), (17.6, 7), (20.6, 7), (17.4, 25)], to: &art.foreground)
    addPolygon([(19.6, 25), (22.8, 9), (25.8, 9), (22.6, 25)], to: &art.foreground)
    addPolygon([(2, 20), (30, 12), (30, 15.2), (2, 23.2)], to: &art.accent)
    return art
  }

  private static func minimalistFullBody() -> StencilArtwork {
    var art = StencilArtwork()
    // Heavy forged single-set monolith representing training economy.
    addPolygon([(10, 6), (16, 3.5), (22, 6), (22, 23), (26, 23), (26, 27.5), (6, 27.5), (6, 23), (10, 23)], to: &art.foreground)
    art.cutout.addRect(CGRect(x: 14.8, y: 8.5, width: 2.4, height: 14.5))
    art.accent.addRect(CGRect(x: 8, y: 14.2, width: 16, height: 3.6))
    return art
  }

  private static func vTaper() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([(3, 6), (13, 6), (16, 14), (19, 6), (29, 6), (19.5, 28), (12.5, 28)], to: &art.foreground)
    addPolygon([(8.5, 6), (16, 23.5), (23.5, 6), (20.5, 6), (16, 17), (11.5, 6)], to: &art.cutout)
    addPolygon([(13.5, 6), (18.5, 6), (16, 11.5)], to: &art.accent)
    return art
  }

  private static func powerhouse() -> StencilArtwork {
    var art = StencilArtwork()
    addPolygon([
      (6, 6), (26, 6), (29, 11), (23, 14), (23, 22),
      (27, 26), (5, 26), (9, 22), (9, 14), (3, 11)
    ], to: &art.foreground)
    addPolygon([(11, 10), (21, 10), (19.5, 18), (12.5, 18)], to: &art.cutout)
    art.accent.addRect(CGRect(x: 13, y: 12.5, width: 6, height: 3.2))
    return art
  }

  private static func classicPhysique() -> StencilArtwork {
    var art = StencilArtwork()
    // Symmetrical golden-era architrave and twin-column pedestal.
    addPolygon([(4, 5), (28, 5), (28, 10), (24, 10), (22, 23), (27, 23), (27, 27.5), (5, 27.5), (5, 23), (10, 23), (8, 10), (4, 10)], to: &art.foreground)
    addPolygon([(11.5, 11.5), (14.2, 11.5), (14.2, 21.5), (11.5, 21.5)], to: &art.cutout)
    addPolygon([(17.8, 11.5), (20.5, 11.5), (20.5, 21.5), (17.8, 21.5)], to: &art.cutout)
    art.accent.addRect(CGRect(x: 12.5, y: 6.2, width: 7, height: 3.4))
    return art
  }

  private static func freeWeightFullBody() -> StencilArtwork {
    var art = StencilArtwork()
    let rotation = CGAffineTransform(translationX: 16, y: 16)
      .rotated(by: -24 * .pi / 180)
      .translatedBy(x: -16, y: -16)

    art.foreground.addRect(CGRect(x: 1, y: 14, width: 30, height: 4))
    art.foreground.addRect(CGRect(x: 6, y: 6.5, width: 4.5, height: 19))
    art.foreground.addRect(CGRect(x: 21.5, y: 6.5, width: 4.5, height: 19))
    art.accent.addRect(CGRect(x: 2.2, y: 9.5, width: 2.8, height: 13))
    art.accent.addRect(CGRect(x: 27, y: 9.5, width: 2.8, height: 13))
    addPolygon([(14.0, 12.2), (16.0, 11.7), (18.0, 19.8), (16.0, 20.3)], to: &art.cutout)

    art.foreground = art.foreground.applying(rotation)
    art.cutout = art.cutout.applying(rotation)
    art.accent = art.accent.applying(rotation)
    return art
  }

  private static func machineFullBody() -> StencilArtwork {
    var art = StencilArtwork()
    art.foreground.addRect(CGRect(x: 6, y: 5, width: 16, height: 22))
    art.cutout.addRect(CGRect(x: 8.5, y: 9.5, width: 11, height: 2.2))
    art.cutout.addRect(CGRect(x: 8.5, y: 14.9, width: 11, height: 2.2))
    art.cutout.addRect(CGRect(x: 8.5, y: 20.3, width: 11, height: 2.2))
    art.accent.addRect(CGRect(x: 18, y: 14.5, width: 10.5, height: 3))
    art.accent.addEllipse(in: CGRect(x: 25.3, y: 13.8, width: 4.4, height: 4.4))
    return art
  }

  private static func hitUpperLowerRotation() -> StencilArtwork {
    var art = StencilArtwork()
    // Opposing rotation chevrons framing a central pivot bar.
    addPolygon([(4, 13), (4, 6), (22, 6), (27, 11), (18, 11), (16, 9), (8, 9), (8, 13)], to: &art.foreground)
    addPolygon([(28, 19), (28, 26), (10, 26), (5, 21), (14, 21), (16, 23), (24, 23), (24, 19)], to: &art.foreground)
    art.accent.addRect(CGRect(x: 6, y: 14.4, width: 20, height: 3.2))
    art.cutout.addRect(CGRect(x: 14.8, y: 12.5, width: 2.4, height: 7))
    return art
  }

  private static func heavyUpperMass() -> StencilArtwork {
    var art = StencilArtwork()
    // Broad trap/yoke trapezoid with collar cutouts and heavy shoulder bar.
    addPolygon([(3, 12), (9, 6), (23, 6), (29, 12), (25, 26), (7, 26)], to: &art.foreground)
    addPolygon([(10.5, 6), (14.5, 6), (12.5, 11.5)], to: &art.cutout)
    addPolygon([(17.5, 6), (21.5, 6), (19.5, 11.5)], to: &art.cutout)
    art.cutout.addRect(CGRect(x: 12, y: 19, width: 8, height: 7))
    art.accent.addRect(CGRect(x: 6, y: 12.8, width: 20, height: 3.8))
    return art
  }

  private static func addPolygon(_ points: [(CGFloat, CGFloat)], to path: inout Path) {
    guard let first = points.first else { return }
    path.move(to: CGPoint(x: first.0, y: first.1))
    for point in points.dropFirst() {
      path.addLine(to: CGPoint(x: point.0, y: point.1))
    }
    path.closeSubpath()
  }
}
