## The config-error banner: a red-ringed box at the top of the screen that
## says what Triad is running and lists the first few config problems.

from ../types/core import Rect
import overlay_text_render
import pixel_buffer

export pixel_buffer

const
  BannerBg = 0xee111318'u32
  BannerRing = 0xffff3b30'u32
  BannerText = 0xfff4f7fb'u32
  BannerDim = 0xffb8c0cc'u32
  BannerPaddingX = 28'i32
  BannerPaddingY = 20'i32
  BannerLineGap = 6'i32
  BannerMinWidth = 420'i32
  BannerScreenMargin = 48'i32
  BannerTopMargin = 24'i32
  BannerTitleStyle = OverlayTextStyle(sizePx: 18.0, color: BannerText)
  BannerBodyStyle = OverlayTextStyle(sizePx: 15.0, color: BannerDim)
  MaxBannerIssues* = 5
  BannerFooter = "Run triad validate-config for details."

proc configErrorPlacement*(screen: Rect, bufferW, bufferH: int32): Rect =
  result.w = bufferW
  result.h = bufferH
  result.x = screen.x + max(0'i32, (screen.w - bufferW) div 2)
  result.y = screen.y + BannerTopMargin

proc bannerBodyLines*(issues: seq[string]): seq[string] =
  ## The issue lines the banner shows, with a count of any it leaves out.
  for i, issue in issues:
    if i >= MaxBannerIssues:
      result.add("+" & $(issues.len - MaxBannerIssues) & " more")
      break
    result.add(issue)
  result.add(BannerFooter)

proc renderConfigErrorBuffer*(
    screen: Rect, title: string, issues: seq[string]
): PixelBuffer =
  let
    body = issues.bannerBodyLines()
    titleH = max(22'i32, BannerTitleStyle.textHeight())
    bodyH = max(18'i32, BannerBodyStyle.textHeight())
    maxW = max(BannerMinWidth, screen.w - BannerScreenMargin * 2)
  var textW = title.textWidth(BannerTitleStyle)
  for line in body:
    textW = max(textW, line.textWidth(BannerBodyStyle))
  let
    width = min(maxW, max(BannerMinWidth, textW + BannerPaddingX * 2))
    innerW = width - BannerPaddingX * 2
    height =
      BannerPaddingY * 2 + titleH + BannerLineGap +
      int32(body.len) * (bodyH + BannerLineGap)

  result = initPixelBuffer(width, height, BannerBg)
  result.strokeRect(0, 0, width, height, 3, BannerRing)

  var y = BannerPaddingY
  result.drawText(
    BannerPaddingX,
    y,
    innerW,
    title.ellipsizeText(innerW, BannerTitleStyle),
    BannerTitleStyle,
  )
  y += titleH + BannerLineGap
  for line in body:
    result.drawText(
      BannerPaddingX,
      y,
      innerW,
      line.ellipsizeText(innerW, BannerBodyStyle),
      BannerBodyStyle,
    )
    y += bodyH + BannerLineGap
