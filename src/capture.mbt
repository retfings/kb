///|
/// Real screen capture using the community package `justjavac/screenshots`
/// (Win32 GDI on Windows, CoreGraphics on macOS, X11 on Linux) and
/// `mizchi/image` (pure-MoonBit PNG decode, bilinear resize, baseline JPEG
/// encode). Only a downscaled JPEG is kept in memory; the temporary PNG is
/// deleted immediately and never sent anywhere except as part of a planner
/// request the user configured.
fn temp_dir() -> String {
  match env_first(["TEMP", "TMP", "TMPDIR"]) {
    Some(d) => if trim_str(d).is_empty() { "." } else { trim_str(d) }
    None => "."
  }
}

///|
fn temp_capture_path() -> String {
  let dir = temp_dir()
  let mut base = dir
  while base.length() > 1 && (base.has_suffix("/") || base.has_suffix("\\")) {
    base = base.substring(start=0, end=base.length() - 1)
  }
  base + "/kb-capture-" + @env.now().to_string() + ".png"
}

///|
/// Capture the whole desktop to PNG, downscale so the long edge is at most
/// `max_edge`, encode JPEG at `jpeg_quality`, and return a Frame for the
/// planner. Fails closed with a readable message when capture is unavailable.
pub async fn capture_screen_frame(
  t : Double,
  seq : Int32,
  max_edge : Int32,
  jpeg_quality : Int32,
) -> Result[Frame, String] {
  let path = temp_capture_path()
  let ok = @screenshots.capture_to_file(
    @screenshots.CaptureTarget::AllDisplays,
    path,
  )
  if !ok {
    @fs.remove(path) catch {
      _ => ()
    }
    return Err(
      "screen capture failed (justjavac/screenshots returned false; check display/permissions)",
    )
  }
  let raw = @fs.read_file(path) catch {
    _ => {
      @fs.remove(path) catch {
        _ => ()
      }
      return Err("screen capture succeeded but the PNG could not be read")
    }
  }
  @fs.remove(path) catch {
    _ => ()
  }
  let bytes = raw.binary()
  let img = @image.decode_image(bytes) catch {
    _ => return Err("screen capture PNG could not be decoded")
  }
  let w0 = img.width
  let h0 = img.height
  if w0 <= 0 || h0 <= 0 {
    return Err("screen capture returned an empty image")
  }
  let edge = if max_edge > 0 { max_edge } else { 1280 }
  let mut w = w0
  let mut h = h0
  let long = if w0 > h0 { w0 } else { h0 }
  if long > edge {
    let scale = edge.to_double() / long.to_double()
    let nw = (w0.to_double() * scale).round().to_int()
    let nh = (h0.to_double() * scale).round().to_int()
    w = if nw < 1 { 1 } else { nw }
    h = if nh < 1 { 1 } else { nh }
  }
  let small = if w == w0 && h == h0 {
    img
  } else {
    @image.resize(img, w, h, @image.ResizeMethod::Bilinear) catch {
      _ => img
    }
  }
  let quality = if jpeg_quality > 0 && jpeg_quality <= 100 {
    jpeg_quality
  } else {
    70
  }
  let jpg = @image.encode_jpeg(
    small,
    quality~,
    subsampling=@image.JpegSubsampling::Yuv420,
  ) catch {
    _ => return Err("screen capture could not be encoded as JPEG")
  }
  let f = Frame::new(w.to_int(), h.to_int(), t, seq)
  f.image_b64 = Some(base64_encode(jpg))
  f.mime = "image/jpeg"
  Ok(f)
}
