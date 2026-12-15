//! cindrly-image (M4 spec §6.6): images to send, as public/js/media.js prepareImage, stricter. Owned by MESSAGES.
//!
//! - Resized when larger than 1.2 MiB or 2560 px on the long side (kept only when smaller than the original, as the
//!   web); a thumbnail at 480 px when the image is over 624 px or 150 KiB.
//! - Metadata is always removed, also when the web would send the file unchanged: JPEG APPn segments other than JFIF,
//!   ICC and Adobe, and comments; PNG `eXIf tEXt zTXt iTXt tIME`; WebP `EXIF` and `XMP ` (VP8X flags cleared). That is
//!   done losslessly on the file's own bytes. When the EXIF orientation is not 1 the image is decoded, turned and
//!   encoded again instead, so dropping the tag never turns a photo sideways.
//! - Encoding makes JPEG (quality 86, thumbnails 72) for opaque images and PNG for images with transparency (the
//!   `image` crate has no lossy WebP encoder). GIF frames go unchanged without comments and XMP; SVG goes unchanged
//!   (an SVG is sent as a file, never drawn inline). What a file is comes from its bytes, not the type it was given.
use image::codecs::jpeg::JpegEncoder;
use image::codecs::png::PngEncoder;
use image::imageops::FilterType;
use image::metadata::Orientation;
use image::{DynamicImage, ImageDecoder, ImageEncoder, ImageReader, Limits};
use std::io::Cursor;

pub const MAX_SIDE: u32 = 2560;
pub const THUMB_SIDE: u32 = 480;
pub const RESIZE_ABOVE_BYTES: usize = 1_258_291; // 1.2 MiB
pub const THUMB_ABOVE_BYTES: usize = 150 * 1024;
/// Larger pictures are refused rather than decoded (memory).
pub const MAX_PIXELS_SIDE: u32 = 16384;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Encoded {
    pub bytes: Vec<u8>,
    pub mime: String,
    pub w: u32,
    pub h: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Prepared {
    pub image: Encoded,
    pub thumb: Option<Encoded>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    /// Not a picture this app sends as one (send it as a file).
    NotAnImage,
    /// The bytes are not a well-formed image of that type.
    Malformed(String),
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Error::NotAnImage => write!(f, "not an image"),
            Error::Malformed(m) => write!(f, "malformed image: {m}"),
        }
    }
}

fn bad(e: impl std::fmt::Display) -> Error {
    Error::Malformed(e.to_string())
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Jpeg,
    Png,
    Webp,
    Gif,
}

fn kind_of(bytes: &[u8]) -> Option<Kind> {
    if bytes.starts_with(&[0xff, 0xd8, 0xff]) {
        Some(Kind::Jpeg)
    } else if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some(Kind::Png)
    } else if bytes.len() >= 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        Some(Kind::Webp)
    } else if bytes.starts_with(b"GIF87a") || bytes.starts_with(b"GIF89a") {
        Some(Kind::Gif)
    } else {
        None
    }
}

fn limits() -> Limits {
    let mut l = Limits::default();
    l.max_image_width = Some(MAX_PIXELS_SIDE);
    l.max_image_height = Some(MAX_PIXELS_SIDE);
    l.max_alloc = Some(512 * 1024 * 1024);
    l
}

fn reader(bytes: &[u8]) -> Result<ImageReader<Cursor<&[u8]>>, Error> {
    let mut r = ImageReader::new(Cursor::new(bytes)).with_guessed_format().map_err(bad)?;
    r.limits(limits());
    Ok(r)
}

/// Decodes with its EXIF orientation applied: (image, the orientation it had).
fn decode(bytes: &[u8]) -> Result<(DynamicImage, Orientation), Error> {
    let mut dec = reader(bytes)?.into_decoder().map_err(bad)?;
    let o = dec.orientation().unwrap_or(Orientation::NoTransforms);
    let mut img = DynamicImage::from_decoder(dec).map_err(bad)?;
    img.apply_orientation(o);
    Ok((img, o))
}

fn opaque(img: &DynamicImage) -> bool {
    if !img.color().has_alpha() {
        return true;
    }
    img.to_rgba8().pixels().all(|p| p.0[3] == 255)
}

/// media.js scaled(): the size after fitting into `max` on the long side.
pub fn fit(w: u32, h: u32, max: u32) -> (u32, u32) {
    let k = (f64::from(max) / f64::from(w.max(h))).min(1.0);
    let s = |x: u32| ((f64::from(x) * k).round() as u32).max(1);
    (s(w), s(h))
}

fn encode(img: &DynamicImage, max: u32, quality: u8) -> Result<Encoded, Error> {
    let (w, h) = fit(img.width(), img.height(), max);
    let scaled = if (w, h) == (img.width(), img.height()) {
        img.clone()
    } else {
        img.resize_exact(w, h, FilterType::CatmullRom)
    };
    let mut out = Vec::new();
    if opaque(&scaled) {
        let rgb = scaled.to_rgb8();
        JpegEncoder::new_with_quality(&mut out, quality)
            .write_image(&rgb, w, h, image::ExtendedColorType::Rgb8)
            .map_err(bad)?;
        Ok(Encoded { bytes: out, mime: "image/jpeg".into(), w, h })
    } else {
        let rgba = scaled.to_rgba8();
        PngEncoder::new(&mut out).write_image(&rgba, w, h, image::ExtendedColorType::Rgba8).map_err(bad)?;
        Ok(Encoded { bytes: out, mime: "image/png".into(), w, h })
    }
}

/// JPEG without APPn segments other than JFIF (APP0), ICC (APP2) and Adobe (APP14), and without comments.
pub fn strip_jpeg(b: &[u8]) -> Result<Vec<u8>, Error> {
    if !b.starts_with(&[0xff, 0xd8]) {
        return Err(bad("no SOI"));
    }
    let mut out = vec![0xff, 0xd8];
    let mut i = 2;
    loop {
        // Fill bytes (0xff) may come before a marker.
        while b.get(i) == Some(&0xff) && b.get(i + 1) == Some(&0xff) {
            i += 1;
        }
        if b.get(i) != Some(&0xff) {
            return Err(bad("no marker"));
        }
        let m = *b.get(i + 1).ok_or_else(|| bad("truncated"))?;
        if m == 0xd9 || (0xd0..=0xd7).contains(&m) || m == 0x01 {
            out.extend_from_slice(&b[i..i + 2]);
            i += 2;
            if m == 0xd9 {
                return Ok(out);
            }
            continue;
        }
        let len = usize::from(u16::from_be_bytes([
            *b.get(i + 2).ok_or_else(|| bad("truncated"))?,
            *b.get(i + 3).ok_or_else(|| bad("truncated"))?,
        ]));
        if len < 2 || i + 2 + len > b.len() {
            return Err(bad("segment length"));
        }
        let seg = &b[i..i + 2 + len];
        let data = &seg[4..];
        let keep = match m {
            0xe0 => data.starts_with(b"JFIF\0"),
            0xe2 => data.starts_with(b"ICC_PROFILE\0"),
            0xee => data.starts_with(b"Adobe"),
            0xe1 | 0xe3..=0xed | 0xef | 0xfe => false,
            _ => true,
        };
        if keep {
            out.extend_from_slice(seg);
        }
        i += 2 + len;
        if m == 0xda {
            // Start of scan: entropy-coded data up to the next marker (stuffed 0xff00 and RSTn are part of it).
            // Progressive files have more tables, scans and possibly APPn/COM after it, which the loop above
            // sorts like any other segment; everything after EOI (MPF images, motion-photo MP4s, trailers) goes.
            let start = i;
            loop {
                match b.get(i) {
                    None => {
                        // No EOI: keep the scan, end the file properly.
                        out.extend_from_slice(&b[start..]);
                        out.extend_from_slice(&[0xff, 0xd9]);
                        return Ok(out);
                    }
                    Some(0xff) => match b.get(i + 1) {
                        Some(0x00) | Some(0xd0..=0xd7) => i += 2,
                        _ => break,
                    },
                    Some(_) => i += 1,
                }
            }
            out.extend_from_slice(&b[start..i]);
        }
    }
}

/// GIF without comment extensions and application extensions other than the animation loop (NETSCAPE2.0,
/// ANIMEXTS1.0); XMP travels in an application extension. Anything after the trailer goes too.
pub fn strip_gif(b: &[u8]) -> Result<Vec<u8>, Error> {
    if b.len() < 13 || !(b.starts_with(b"GIF87a") || b.starts_with(b"GIF89a")) {
        return Err(bad("no GIF header"));
    }
    // Header, logical screen descriptor and the global colour table.
    let mut i = 13;
    if b[10] & 0x80 != 0 {
        i += 3 << ((b[10] & 0x07) + 1);
    }
    if i > b.len() {
        return Err(bad("truncated colour table"));
    }
    let mut out = b[..i].to_vec();
    // Data sub-blocks up to and including the terminator: the index after them.
    let blocks = |mut j: usize| -> Result<usize, Error> {
        loop {
            let n = usize::from(*b.get(j).ok_or_else(|| bad("truncated sub-block"))?);
            j += 1;
            if n == 0 {
                return Ok(j);
            }
            j += n;
            if j > b.len() {
                return Err(bad("truncated sub-block"));
            }
        }
    };
    loop {
        match b.get(i) {
            Some(0x3b) | None => {
                out.push(0x3b);
                return Ok(out);
            }
            Some(0x21) => {
                let label = *b.get(i + 1).ok_or_else(|| bad("truncated extension"))?;
                let end = blocks(i + 2)?;
                let keep = match label {
                    0xfe => false,
                    0xff => {
                        let id = b.get(i + 3..i + 14).unwrap_or_default();
                        b.get(i + 2) == Some(&11) && (id == b"NETSCAPE2.0" || id == b"ANIMEXTS1.0")
                    }
                    _ => true,
                };
                if keep {
                    out.extend_from_slice(&b[i..end]);
                }
                i = end;
            }
            Some(0x2c) => {
                let flags = *b.get(i + 9).ok_or_else(|| bad("truncated image descriptor"))?;
                let mut j = i + 10;
                if flags & 0x80 != 0 {
                    j += 3 << ((flags & 0x07) + 1);
                }
                // LZW minimum code size, then the image data's sub-blocks.
                let end = blocks(j + 1)?;
                out.extend_from_slice(&b[i..end]);
                i = end;
            }
            Some(_) => return Err(bad("unknown GIF block")),
        }
    }
}

/// PNG without `eXIf tEXt zTXt iTXt tIME`.
pub fn strip_png(b: &[u8]) -> Result<Vec<u8>, Error> {
    let mut out = b[..8].to_vec();
    let mut i = 8;
    while i < b.len() {
        if i + 12 > b.len() {
            return Err(bad("truncated chunk"));
        }
        let len = u32::from_be_bytes(b[i..i + 4].try_into().expect("4 bytes")) as usize;
        let end = i.checked_add(12 + len).filter(|e| *e <= b.len()).ok_or_else(|| bad("chunk length"))?;
        let ty = &b[i + 4..i + 8];
        if !matches!(ty, b"eXIf" | b"tEXt" | b"zTXt" | b"iTXt" | b"tIME") {
            out.extend_from_slice(&b[i..end]);
        }
        i = end;
        if ty == b"IEND" {
            break;
        }
    }
    Ok(out)
}

/// WebP without `EXIF` and `XMP ` chunks, the VP8X flags for them cleared.
pub fn strip_webp(b: &[u8]) -> Result<Vec<u8>, Error> {
    let mut body = b"WEBP".to_vec();
    let mut i = 12;
    while i < b.len() {
        if i + 8 > b.len() {
            return Err(bad("truncated chunk"));
        }
        let fourcc = &b[i..i + 4];
        let len = u32::from_le_bytes(b[i + 4..i + 8].try_into().expect("4 bytes")) as usize;
        let padded = len + (len & 1);
        let end = (i + 8).checked_add(padded).ok_or_else(|| bad("chunk length"))?;
        if end > b.len() && i + 8 + len > b.len() {
            return Err(bad("chunk length"));
        }
        let end = end.min(b.len());
        match fourcc {
            b"EXIF" | b"XMP " => {}
            b"VP8X" => {
                let mut c = b[i..end].to_vec();
                if c.len() > 8 {
                    c[8] &= !(0x08 | 0x04);
                }
                body.extend_from_slice(&c);
            }
            _ => body.extend_from_slice(&b[i..end]),
        }
        i = end;
    }
    let mut out = b"RIFF".to_vec();
    out.extend_from_slice(&u32::try_from(body.len()).map_err(bad)?.to_le_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

/// media.js prepareImage, stricter (see the top of this file).
pub fn prepare_image(bytes: &[u8], mime: &str) -> Result<Prepared, Error> {
    let lower = mime.to_ascii_lowercase();
    // The bytes decide what this is, never the name the platform gave it ("image/jpg", "application/octet-stream"
    // for a picture still has its metadata removed).
    let Some(kind) = kind_of(bytes) else {
        if lower.starts_with("image/") && lower.contains("svg") {
            return Ok(Prepared {
                image: Encoded { bytes: bytes.to_vec(), mime: mime.into(), w: 0, h: 0 },
                thumb: None,
            });
        }
        return Err(Error::NotAnImage);
    };
    if kind == Kind::Gif {
        let (w, h) = reader(bytes)?.into_dimensions().map_err(bad)?;
        return Ok(Prepared {
            image: Encoded { bytes: strip_gif(bytes)?, mime: "image/gif".into(), w, h },
            thumb: None,
        });
    }
    let (img, orientation) = decode(bytes)?;
    let (w, h) = (img.width(), img.height());
    let own_mime = match kind {
        Kind::Jpeg => "image/jpeg",
        Kind::Png => "image/png",
        _ => "image/webp",
    };
    let mut image = if orientation != Orientation::NoTransforms {
        encode(&img, u32::MAX, 86)?
    } else {
        let stripped = match kind {
            Kind::Jpeg => strip_jpeg(bytes)?,
            Kind::Png => strip_png(bytes)?,
            _ => strip_webp(bytes)?,
        };
        Encoded { bytes: stripped, mime: own_mime.into(), w, h }
    };
    if bytes.len() > RESIZE_ABOVE_BYTES || w.max(h) > MAX_SIDE {
        let big = encode(&img, MAX_SIDE, 86)?;
        if big.bytes.len() < image.bytes.len() {
            image = big;
        }
    }
    let thumb = if w.max(h) > THUMB_SIDE * 13 / 10 || bytes.len() > THUMB_ABOVE_BYTES {
        Some(encode(&img, THUMB_SIDE, 72)?)
    } else {
        None
    };
    Ok(Prepared { image, thumb })
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::{Rgb, RgbImage, Rgba, RgbaImage};

    fn jpeg(w: u32, h: u32) -> Vec<u8> {
        let img = RgbImage::from_fn(w, h, |x, y| Rgb([(x % 256) as u8, (y % 256) as u8, 128]));
        let mut out = Vec::new();
        JpegEncoder::new_with_quality(&mut out, 90).write_image(&img, w, h, image::ExtendedColorType::Rgb8).unwrap();
        out
    }

    /// A JPEG with an EXIF segment (GPS-like payload and an orientation) inserted after SOI.
    fn with_exif(j: &[u8], orientation: u16) -> Vec<u8> {
        let mut tiff = b"MM\0\x2a\0\0\0\x08\0\x01".to_vec();
        tiff.extend_from_slice(&[0x01, 0x12, 0, 3, 0, 0, 0, 1]);
        tiff.extend_from_slice(&orientation.to_be_bytes());
        tiff.extend_from_slice(&[0, 0, 0, 0, 0, 0]);
        tiff.extend_from_slice(b"GPS 51.5N 0.1W secret place");
        let mut seg = b"Exif\0\0".to_vec();
        seg.extend_from_slice(&tiff);
        let mut out = j[..2].to_vec();
        out.extend_from_slice(&[0xff, 0xe1]);
        out.extend_from_slice(&((seg.len() + 2) as u16).to_be_bytes());
        out.extend_from_slice(&seg);
        out.extend_from_slice(&[0xff, 0xfe, 0, 9]);
        out.extend_from_slice(b"comment");
        out.extend_from_slice(&j[2..]);
        out
    }

    fn contains(h: &[u8], n: &[u8]) -> bool {
        h.windows(n.len()).any(|w| w == n)
    }

    #[test]
    fn jpeg_metadata_goes_losslessly() {
        let j = jpeg(64, 32);
        let e = with_exif(&j, 1);
        assert!(contains(&e, b"secret place"));
        let p = prepare_image(&e, "image/jpeg").unwrap();
        assert!(!contains(&p.image.bytes, b"secret place"));
        assert!(!contains(&p.image.bytes, b"comment"));
        assert_eq!(p.image.bytes, j, "only the metadata went");
        assert_eq!((p.image.w, p.image.h), (64, 32));
        assert!(p.thumb.is_none());
    }

    #[test]
    fn jpeg_segments_after_a_scan_and_anything_after_eoi_go() {
        let j = jpeg(64, 32);
        assert!(j.ends_with(&[0xff, 0xd9]));
        let exif = with_exif(&jpeg(8, 8), 1);
        // A motion photo / MPF / trailer: a second JPEG with EXIF, then an MP4-like box, after EOI.
        let mut trailer = j.clone();
        trailer.extend_from_slice(&exif);
        trailer.extend_from_slice(b"\0\0\0\x18ftypmp42 gps-in-the-mp4");
        assert_eq!(strip_jpeg(&trailer).unwrap(), j, "everything after the first EOI goes");
        // An APP1 and a COM between scans (as a progressive file may have), before EOI.
        let mut between = j[..j.len() - 2].to_vec();
        between.extend_from_slice(&exif[2..exif.len() - 2]);
        between.extend_from_slice(&[0xff, 0xd9]);
        let out = strip_jpeg(&between).unwrap();
        assert!(!contains(&out, b"secret place") && !contains(&out, b"comment"));
        // The second image's tables and scan (kept as any segment is) stay decodable; the metadata doesn't.
        assert!(out.starts_with(&j[..j.len() - 2]));
        // Entropy data with stuffed bytes and restart markers is copied as is; a file without EOI is ended.
        let mut rst = j[..j.len() - 2].to_vec();
        rst.extend_from_slice(&[0x12, 0xff, 0x00, 0x34, 0xff, 0xd0, 0x56]);
        let out = strip_jpeg(&rst).unwrap();
        assert!(out.ends_with(&[0x12, 0xff, 0x00, 0x34, 0xff, 0xd0, 0x56, 0xff, 0xd9]));
        let p = prepare_image(&trailer, "image/jpeg").unwrap();
        assert!(!contains(&p.image.bytes, b"gps-in-the-mp4") && !contains(&p.image.bytes, b"secret place"));
    }

    #[test]
    fn the_bytes_decide_not_the_type_the_platform_gave() {
        let e = with_exif(&jpeg(64, 32), 1);
        for mime in ["image/jpg", "image/pjpeg", "application/octet-stream", ""] {
            let p = prepare_image(&e, mime).unwrap();
            assert!(!contains(&p.image.bytes, b"secret place"), "{mime}");
            assert_eq!(p.image.mime, "image/jpeg");
        }
        assert_eq!(prepare_image(b"%PDF-1.7", "image/jpeg"), Err(Error::NotAnImage));
        assert_eq!(prepare_image(b"<svg/>", "image/svg+xml").unwrap().image.mime, "image/svg+xml");
    }

    fn gif() -> Vec<u8> {
        let img = RgbaImage::from_fn(4, 4, |x, _| Rgba([x as u8 * 60, 0, 0, 255]));
        let mut out = Vec::new();
        {
            let mut enc = image::codecs::gif::GifEncoder::new(&mut out);
            enc.set_repeat(image::codecs::gif::Repeat::Infinite).unwrap();
            enc.encode_frame(image::Frame::new(img.clone())).unwrap();
            enc.encode_frame(image::Frame::new(img)).unwrap();
        }
        out
    }

    #[test]
    fn gif_comments_and_xmp_go_the_loop_stays() {
        let g = gif();
        assert!(contains(&g, b"NETSCAPE2.0"));
        // A comment and an XMP application extension before the first frame, junk after the trailer.
        let at = g.windows(3).position(|w| w == [0x21, 0xff, 0x0b]).unwrap();
        let mut with = g[..at].to_vec();
        with.extend_from_slice(&[0x21, 0xfe, 9]);
        with.extend_from_slice(b"home addr");
        with.push(0);
        with.extend_from_slice(&[0x21, 0xff, 11]);
        with.extend_from_slice(b"XMP DataXMP");
        with.extend_from_slice(&[12]);
        with.extend_from_slice(b"GPS 51.5N 0W");
        with.push(0);
        with.extend_from_slice(&g[at..]);
        with.extend_from_slice(b"trailing secret place");
        let p = prepare_image(&with, "image/gif").unwrap();
        assert_eq!(p.image.bytes, g, "only the metadata went");
        assert_eq!((p.image.w, p.image.h), (4, 4));
        assert!(strip_gif(b"GIF89a").is_err());
    }

    #[test]
    fn rotated_photo_is_turned_then_reencoded() {
        let e = with_exif(&jpeg(64, 32), 6);
        let p = prepare_image(&e, "image/jpeg").unwrap();
        assert!(!contains(&p.image.bytes, b"secret place"));
        assert_eq!((p.image.w, p.image.h), (32, 64));
        assert_eq!(p.image.mime, "image/jpeg");
    }

    #[test]
    fn big_photo_is_resized_with_a_thumbnail() {
        let p = prepare_image(&jpeg(3000, 1000), "image/jpeg").unwrap();
        assert_eq!((p.image.w, p.image.h), (2560, 853));
        let t = p.thumb.unwrap();
        assert_eq!((t.w, t.h), (480, 160));
        assert_eq!(t.mime, "image/jpeg");
    }

    #[test]
    fn png_with_alpha_stays_png_and_loses_text() {
        let img = RgbaImage::from_fn(700, 10, |x, _| Rgba([0, 0, 0, (x % 256) as u8]));
        let mut png = Vec::new();
        PngEncoder::new(&mut png).write_image(&img, 700, 10, image::ExtendedColorType::Rgba8).unwrap();
        // A tEXt chunk after IHDR (8 + 25 bytes).
        let mut text = Vec::new();
        let data = b"Comment\0where I live";
        text.extend_from_slice(&(data.len() as u32).to_be_bytes());
        text.extend_from_slice(b"tEXt");
        text.extend_from_slice(data);
        text.extend_from_slice(&[0, 0, 0, 0]);
        let mut with = png[..33].to_vec();
        with.extend_from_slice(&text);
        with.extend_from_slice(&png[33..]);
        let p = prepare_image(&with, "image/png").unwrap();
        assert_eq!(p.image.bytes, png);
        let t = p.thumb.unwrap();
        assert_eq!(t.mime, "image/png");
        assert_eq!((t.w, t.h), (480, 7));
    }

    #[test]
    fn webp_chunks_and_flags() {
        let mut w = b"RIFF\0\0\0\0WEBP".to_vec();
        w.extend_from_slice(b"VP8X\x0a\0\0\0\x0c\0\0\0\0\0\0\0\0\0");
        w.extend_from_slice(b"EXIF\x03\0\0\0abc\0");
        w.extend_from_slice(b"XMP \x02\0\0\0xy");
        let s = strip_webp(&w).unwrap();
        assert_eq!(&s[12..16], b"VP8X");
        assert_eq!(s[20], 0);
        assert!(!contains(&s, b"EXIF") && !contains(&s, b"XMP "));
        assert_eq!(u32::from_le_bytes(s[4..8].try_into().unwrap()) as usize, s.len() - 8);
    }

    #[test]
    fn odd_inputs() {
        assert_eq!(prepare_image(b"hello", "text/plain"), Err(Error::NotAnImage));
        assert_eq!(prepare_image(b"hello", "image/png"), Err(Error::NotAnImage));
        assert!(prepare_image(b"\xff\xd8\xff\xe1\xff\xff", "image/jpeg").is_err());
        let svg = prepare_image(b"<svg/>", "image/svg+xml").unwrap();
        assert_eq!(svg.image.bytes, b"<svg/>");
    }
}
