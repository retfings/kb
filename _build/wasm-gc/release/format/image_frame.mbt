///|
/// Optional: attach a JPEG/PNG file as the frame for every turn and read its
/// pixel dimensions from the file header.
pub async fn load_image_frame(
  path : String,
  t : Double,
  seq : Int32,
) -> Result[Frame, String] {
  let data = @fs.read_file(path) catch {
    _ => return Err("cannot read image '\{path}'")
  }
  let bytes = data.binary()
  let (w, h) = image_dimensions(bytes)
  let b64 = base64_encode(bytes)
  let mime = if is_png(bytes) { "image/png" } else { "image/jpeg" }
  let f = Frame::new(w, h, t, seq)
  f.image_b64 = Some(b64)
  f.mime = mime
  Ok(f)
}

///|
fn is_png(bytes : Bytes) -> Bool {
  bytes.length() >= 8 &&
  bytes[0] == 0x89 &&
  bytes[1] == 0x50 &&
  bytes[2] == 0x4E &&
  bytes[3] == 0x47
}

///|
fn be16(bytes : Bytes, i : Int32) -> Int32 {
  bytes[i].to_int() * 256 + bytes[i + 1].to_int()
}

///|
fn be32(bytes : Bytes, i : Int32) -> Int32 {
  bytes[i].to_int() * 16777216 +
  bytes[i + 1].to_int() * 65536 +
  bytes[i + 2].to_int() * 256 +
  bytes[i + 3].to_int()
}

///|
/// Read width/height from PNG IHDR or JPEG SOF markers; fallback 1280x720.
fn image_dimensions(bytes : Bytes) -> (Int32, Int32) {
  let n = bytes.length()
  if is_png(bytes) && n >= 24 {
    return (be32(bytes, 16), be32(bytes, 20))
  }
  if n > 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
    let mut i = 2
    while i + 9 < n {
      if bytes[i] != 0xFF {
        i += 1
        continue
      }
      let mut marker = bytes[i + 1].to_int()
      while marker == 0xFF && i + 2 < n {
        i += 1
        marker = bytes[i + 1].to_int()
      }
      if marker == 0xD8 || marker == 0xD9 || (marker >= 0xD0 && marker <= 0xD7) {
        i += 2
        continue
      }
      if i + 3 >= n {
        break
      }
      let seg_len = be16(bytes, i + 2)
      let is_sof = (marker >= 0xC0 && marker <= 0xC3) ||
        (marker >= 0xC5 && marker <= 0xC7) ||
        (marker >= 0xC9 && marker <= 0xCB) ||
        (marker >= 0xCD && marker <= 0xCF)
      if is_sof && i + 8 < n {
        let h = be16(bytes, i + 5)
        let w = be16(bytes, i + 7)
        if w > 0 && h > 0 {
          return (w, h)
        }
      }
      if seg_len < 2 {
        break
      }
      i += 2 + seg_len
    }
  }
  (1280, 720)
}
