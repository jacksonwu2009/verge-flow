// SPDX-License-Identifier: GPL-3.0-only
import { url } from '@kit.ArkTS'
import { common } from '@kit.AbilityKit'
import { fileIo as fs, fileUri } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { scanCore, detectBarcode, scanBarcode } from '@kit.ScanKit'
import { systemShare } from '@kit.ShareKit'
import { uniformTypeDescriptor } from '@kit.ArkData'
import { site } from './Models'
import { QRMatrix } from './QRMatrix'
import { encode } from './Strings'

function clean(raw: string): boolean {
  return raw.length > 0 && raw.length <= 16384 &&
    !/[\s\u0000-\u001f\u007f-\u009f\u00ad\u061c\u200b-\u200f\u202a-\u202e\u2060-\u206f\ufeff\ufffd\\<>"]|%(?![A-Fa-f0-9]{2})/.test(raw)
}

function address(raw: string): boolean {
  if (!clean(raw) || !site(raw) || site(raw).includes('%')) { return false }
  try {
    const uri = url.URL.parseURL(raw)
    return !!uri.hostname && !uri.username && !uri.password &&
      (!uri.port || (Number(uri.port) >= 1 && Number(uri.port) <= 65535))
  } catch (_) { return false }
}

// Only unwrap an import link. A raw URL may contain '+' and '%' in a
// signed query so it must be passed to Store verbatim.
export function subscriptionLink(raw: string): string {
  if (address(raw)) { return raw }
  if (!clean(raw) || !/^(clash(-verge)?:\/\/install-config|vergeflow:\/\/import)\?/i.test(raw)) { return '' }
  const query = raw.substring(raw.indexOf('?')+1)
  const fields = query.match(/(^|&)url=/ig)
  if (!fields || fields.length !== 1) { return '' }
  const offset = query.search(/(^|&)url=/i)
  let value = query.substring(offset+fields[0].length)
  if (address(value)) { return value }
  value = value.split('&')[0]
  try {
    for (let i=0; i<2; i++) {
      value = decodeURIComponent(value)
      if (address(value)) { return value }
    }
  } catch (_) {}
  return ''
}

export function shortAddress(link: string): string {
  if (!address(link)) { return '' }
  const uri = url.URL.parseURL(link)
  return uri.protocol+'//'+uri.host+'/••••••'
}

export function readResult(codes: scanBarcode.ScanResult[]): string {
  if (!codes || codes.length !== 1 || codes[0].scanType !== scanCore.ScanType.QR_CODE) { return '' }
  const raw=codes[0].originalValue ?? ''
  // Validate a candidate node in the shared parser before showing a confirmation sheet.
  return raw.startsWith('vless://') && clean(raw) ? raw : subscriptionLink(raw)
}

// The photo chooser gives the app a single temporary URI, never blanket
// gallery access. ScanKit runs on the device, without a remote converter.
export async function photoCode(): Promise<string | undefined> {
  const options = new photoAccessHelper.PhotoSelectOptions()
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE
  options.maxSelectNumber = 1
  const photos = await new photoAccessHelper.PhotoViewPicker().select(options)
  if (!photos.photoUris.length) { return undefined }
  const uri = photos.photoUris[0]
  const result = await detectBarcode.decode({uri:uri},
    {scanTypes:[scanCore.ScanType.QR_CODE],enableMultiMode:true})
  return readResult(result)
}

export async function createCode(link: string, node: boolean = false): Promise<image.PixelMap> {
  if (node ? !(clean(link) && link.startsWith('vless://') && link.includes('@')) : !address(link)) { throw new Error('qr_invalid') }
  const matrix = new QRMatrix(encode(link))
  const scale = Math.floor(1280/(matrix.size+8))
  const edge = (matrix.size+8)*scale
  const pixels = new Uint32Array(edge*edge)
  pixels.fill(0xffffffff)
  for (let y = 0; y < matrix.size; y++) {
    const start = (y+4)*scale*edge
    for (let x = 0; x < matrix.size; x++) {
      if (!matrix.cells[y*matrix.size+x]) { continue }
      const first = start + (x+4)*scale
      pixels.fill(0xff3d2114,first,first+scale)
    }
    for (let dy = 1; dy < scale; dy++) { pixels.copyWithin(start+dy*edge,start,start+edge) }
  }
  return image.createPixelMap(pixels.buffer, {size:{width:edge,height:edge},
    srcPixelFormat:image.PixelMapFormat.RGBA_8888,pixelFormat:image.PixelMapFormat.RGBA_8888})
}

const lifetime: number = 600000
function removeTemp(path: string): void {
  try { fs.unlinkSync(path) } catch (_) {}
}
export function clearShares(context: common.UIAbilityContext): void {
  try {
    for (const name of fs.listFileSync(context.cacheDir)) {
      if (!/^vf-code-\d+\.png$/.test(name)) { continue }
      const created = Number(name.substring(8,name.length-4))
      if (created < Date.now()-lifetime || created > Date.now()) { removeTemp(context.cacheDir+'/'+name) }
    }
  } catch (_) {}
}

async function writeImage(uri: string, data: ArrayBuffer, create: boolean): Promise<void> {
  const mode = create ? fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC : fs.OpenMode.WRITE_ONLY
  const file = await fs.open(uri,mode)
  try {
    if ((await fs.write(file.fd,data)) !== data.byteLength) { throw new Error('failed') }
  } finally { await fs.close(file) }
}

// Share a private, short-lived PNG, not a text URL. Only the explicit
// save action writes an image to the media library with system consent.
export async function exportCode(context: common.UIAbilityContext, map: image.PixelMap, save: boolean): Promise<boolean> {
  const packer = image.createImagePacker()
  const file = context.cacheDir+'/vf-code-'+String(Date.now())+'.png'
  let keep = false
  try {
    const png = await packer.packToData(map,{format:'image/png',quality:100})
    await writeImage(file,png,true)
    const uri = fileUri.getUriFromPath(file)
    if (save) {
      const library = photoAccessHelper.getPhotoAccessHelper(context)
      try {
        const assets = await library.showAssetsCreationDialog([uri],[{title:'VergeFlow',fileNameExtension:'png',
          photoType:photoAccessHelper.PhotoType.IMAGE}])
        if (!assets.length) { return false }
        await writeImage(assets[0],png,false)
      } finally { await library.release() }
    } else {
      const shared = new systemShare.SharedData({utd:uniformTypeDescriptor.UniformDataType.PNG,
        uri:uri,title:'Verge Flow',thumbnailUri:uri})
      const share = new systemShare.ShareController(shared)
      await share.show(context,{previewMode:systemShare.SharePreviewMode.DETAIL})
      keep = true
      setTimeout(() => { removeTemp(file) }, lifetime)
    }
    return true
  } finally {
    if (!keep) { removeTemp(file) }
    await packer.release()
  }
}
