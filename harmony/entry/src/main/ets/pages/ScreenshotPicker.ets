import { common } from '@kit.AbilityKit'
import { readChinese } from 'libexpressocr.so'
import { textRecognition } from '@kit.CoreVisionKit'
import { fileIo } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { check, Problem } from '../common/data/Rules'
import { MallScreenshot } from '../common/data/MallScreenshot'

class Piece {
  value: string
  x: number
  mid: number
  height: number
  constructor(line: textRecognition.TextLine) {
    this.value = line.value
    const ys = line.cornerPoints.map((pt: textRecognition.PixelPoint) => pt.y)
    this.x = Math.min(...line.cornerPoints.map((pt: textRecognition.PixelPoint) => pt.x))
    this.mid = (Math.min(...ys) + Math.max(...ys)) / 2
    this.height = Math.max(1, Math.max(...ys) - Math.min(...ys))
  }
}

async function readText(pixels: image.PixelMap): Promise<textRecognition.TextRecognitionResult> {
  let initialized = false
  try {
    initialized = await textRecognition.init()
    if (!initialized) {
      throw new Problem('当前设备未能启动文字识别，请稍后重试或切换到手动填写。', 'ocr_unavailable')
    }
    const info: textRecognition.VisionInfo = { pixelMap: pixels }
    return await textRecognition.recognizeText(info)
  } catch (err) {
    if (err instanceof Problem) { throw err }
    throw new Problem('本机文字识别服务暂时不可用，请稍后重试或切换到手动填写。', 'ocr_service')
  } finally {
    if (initialized) {
      try { await textRecognition.release() } catch (_) { /* Already released by the OS. */ }
    }
  }
}

// The supplied buffer is a decoded image, never a path or a network resource.
async function offlineOrder(pixels: image.PixelMap, ctx: common.Context): Promise<MallScreenshot> {
  let text = ''
  try {
    const info = await pixels.getImageInfo()
    const raw = new ArrayBuffer(info.size.width * info.size.height * 4)
    await pixels.readPixelsToBuffer(raw)
    const data = await ctx.resourceManager.getRawFileContent('chi_sim.traineddata')
    const task: Promise<string> = readChinese(raw, info.size.width, info.size.height, data.buffer as ArrayBuffer)
    text = await task
  } catch (_) {
    throw new Problem('本机文字识别暂时不可用，请稍后重试或切换到手动填写。', 'ocr_service')
  }
  return MallScreenshot.parse(text.split(/\r?\n/))
}

let inUse = false

export async function recognizeOrder(pixels: image.PixelMap, ctx: common.Context): Promise<MallScreenshot> {
  if (inUse) { throw new Problem('正在识别上一张截图，请稍候重试') }
  inUse = true
  try {
    let result: textRecognition.TextRecognitionResult
    try {
      result = await readText(pixels)
    } catch (_) {
      return await offlineOrder(pixels, ctx)
    }
    // An ambiguous, historical or multi-package result must not be reinterpreted.
    if (!result.value.trim() && result.blocks.length === 0) { return await offlineOrder(pixels, ctx) }
    return extractOrder(result)
  } finally { inUse = false }
}

function extractOrder(result: textRecognition.TextRecognitionResult): MallScreenshot {
  const parts: Piece[] = []
  result.blocks.forEach((b: textRecognition.TextBlock) => {
    b.lines.forEach((l: textRecognition.TextLine) => { if (parts.length < 500) { parts.push(new Piece(l)) } })
  })
  const rows: Piece[][] = []
  parts.sort((a: Piece, b: Piece) => a.mid - b.mid)
  for (const p of parts) {
    const last = rows.length > 0 ? rows[rows.length - 1][0] : undefined
    if (last && Math.abs(last.mid - p.mid) <= Math.min(last.height, p.height) * 0.46) {
      rows[rows.length - 1].push(p)
    } else { rows.push([p]) }
  }
  if (!rows.length) { return MallScreenshot.parse([result.value]) }
  return MallScreenshot.parse(rows.map((row: Piece[]) =>
    row.sort((a: Piece, b: Piece) => a.x - b.x).map((p: Piece) => p.value).join(' ')))
}

export async function chooseOrder(ctx: common.Context): Promise<MallScreenshot | undefined> {
  const options = new photoAccessHelper.PhotoSelectOptions()
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
  options.maxSelectNumber = 1
  const picker = new photoAccessHelper.PhotoViewPicker()
  const picked = await picker.select(options)
  const uri = picked.photoUris[0]
  if (!uri) { return undefined }
  const file = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY)
  let src: image.ImageSource | undefined = undefined
  let pixels: image.PixelMap | undefined = undefined
  try {
    src = image.createImageSource(file.fd)
    const info = await src.getImageInfo(0)
    const size = info.size
    check(size.width > 0 && size.height > 0, '请选择清晰的本机截图')
    const scale = Math.min(1, 4096 / Math.max(size.width, size.height), Math.sqrt(6000000 / (size.width * size.height)))
    const decode: image.DecodingOptions = {
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      desiredSize: { width: Math.max(1, Math.floor(size.width * scale)), height: Math.max(1, Math.floor(size.height * scale)) }
    }
    pixels = await src.createPixelMap(decode)
    return await recognizeOrder(pixels, ctx)
  } finally {
    try { await pixels?.release() } finally {
      try { await src?.release() } finally { await fileIo.close(file) }
    }
  }
}
