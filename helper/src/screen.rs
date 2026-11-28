//! Copy what is on the reMarkable 2 screen, for firmware 3.24 and later.
//!
//! The method (where xochitl keeps its frame buffer) follows ghostwriter and
//! goMarkableStream, both MIT licensed.

use base64::{engine::general_purpose::STANDARD, Engine};
use std::fs::File;
use std::os::unix::fs::FileExt;

const WIDTH: usize = 1404;
const HEIGHT: usize = 1872;
/// Offset of the current frame within the mapping that follows /dev/fb0.
const FRAME_OFFSET: u64 = 2_629_632 + 8;
/// A selected part must be at least this wide and tall, in screen pixels.
const MIN_PART: usize = 40;
/// A part with more pixels than this is sent at half size, like a whole page.
const FULL_SIZE_LIMIT: usize = WIDTH * HEIGHT / 4;

/// A greyscale copy of the screen, at full size.
pub struct Page {
    grey: Vec<u8>,
    width: usize,
    height: usize,
}

/// A rectangle inside a page.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Part {
    left: usize,
    top: usize,
    width: usize,
    height: usize,
}

impl Page {
    pub fn new(grey: Vec<u8>, width: usize, height: usize) -> Page {
        assert_eq!(grey.len(), width * height);
        Page { grey, width, height }
    }

    /// The rectangle given in screen pixels, kept inside the page. None if what
    /// is left is too small to be meant.
    pub fn part(&self, x: f64, y: f64, width: f64, height: f64) -> Option<Part> {
        if ![x, y, width, height].iter().all(|v| v.is_finite()) {
            return None;
        }
        let clamp = |v: f64, limit: usize| v.round().clamp(0.0, limit as f64) as usize;
        let (left, right) = (clamp(x, self.width), clamp(x + width, self.width));
        let (top, bottom) = (clamp(y, self.height), clamp(y + height, self.height));
        (right >= left + MIN_PART && bottom >= top + MIN_PART).then(|| Part {
            left,
            top,
            width: right - left,
            height: bottom - top,
        })
    }

    /// A greyscale PNG, base64 encoded: the whole page at half size, or only the
    /// part, at full size unless it is large.
    pub fn png(&self, part: Option<Part>) -> Result<String, String> {
        let Some(part) = part else {
            return encode(&halve(&self.grey, self.width, self.height), self.width / 2, self.height / 2);
        };
        let mut cut = Vec::with_capacity(part.width * part.height);
        for row in part.top..part.top + part.height {
            let start = row * self.width + part.left;
            cut.extend_from_slice(&self.grey[start..start + part.width]);
        }
        if part.width * part.height > FULL_SIZE_LIMIT {
            encode(&halve(&cut, part.width, part.height), part.width / 2, part.height / 2)
        } else {
            encode(&cut, part.width, part.height)
        }
    }
}

pub fn capture() -> Result<Page, String> {
    let pid = xochitl_pid().ok_or("The tablet interface is not running.")?;
    let maps = std::fs::read_to_string(format!("/proc/{pid}/maps")).map_err(|_| "Couldn't read the screen.")?;
    let address = frame_address(&maps).ok_or("Couldn't find the screen.")?;
    let memory = File::open(format!("/proc/{pid}/mem")).map_err(|_| "Couldn't read the screen.")?;
    let mut frame = vec![0u8; WIDTH * HEIGHT * 4];
    memory.read_exact_at(&mut frame, address).map_err(|_| "Couldn't read the screen.")?;
    // Real screen pixels are fully opaque. Anything else means the wrong memory.
    if !frame.chunks_exact(4).step_by(997).all(|pixel| pixel[3] == 0xff) {
        return Err("The screen layout isn't the one expected for this software version.".into());
    }
    Ok(Page::new(grey(&frame), WIDTH, HEIGHT))
}

fn xochitl_pid() -> Option<u32> {
    std::fs::read_dir("/proc").ok()?.flatten().find_map(|entry| {
        let pid: u32 = entry.file_name().to_str()?.parse().ok()?;
        let name = std::fs::read_to_string(entry.path().join("comm")).ok()?;
        (name.trim() == "xochitl").then_some(pid)
    })
}

/// Start of the mapping that follows the last /dev/fb0 mapping, plus the frame offset.
fn frame_address(maps: &str) -> Option<u64> {
    let lines: Vec<&str> = maps.lines().collect();
    let last = lines.iter().rposition(|line| line.contains("/dev/fb0"))?;
    let start = lines.get(last + 1)?.split('-').next()?;
    Some(u64::from_str_radix(start, 16).ok()? + FRAME_OFFSET)
}

/// The brightness of each BGRA pixel.
fn grey(bgra: &[u8]) -> Vec<u8> {
    bgra.chunks_exact(4)
        .map(|p| ((p[2] as u32 * 299 + p[1] as u32 * 587 + p[0] as u32 * 114) / 1000) as u8)
        .collect()
}

/// Shrink to half size, averaging each 2 x 2 block.
fn halve(grey: &[u8], width: usize, height: usize) -> Vec<u8> {
    let at = |x: usize, y: usize| grey[y * width + x] as u32;
    let mut out = Vec::with_capacity(width / 2 * (height / 2));
    for y in (0..height / 2 * 2).step_by(2) {
        for x in (0..width / 2 * 2).step_by(2) {
            out.push(((at(x, y) + at(x + 1, y) + at(x, y + 1) + at(x + 1, y + 1)) / 4) as u8);
        }
    }
    out
}

fn encode(grey: &[u8], width: usize, height: usize) -> Result<String, String> {
    let mut data = Vec::new();
    {
        let mut encoder = png::Encoder::new(&mut data, width as u32, height as u32);
        encoder.set_color(png::ColorType::Grayscale);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header().map_err(|_| "Couldn't prepare the page image.")?;
        writer.write_image_data(grey).map_err(|_| "Couldn't prepare the page image.")?;
    }
    Ok(STANDARD.encode(data))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Size and pixels of an encoded image.
    fn decode(image: &str) -> (u32, u32, Vec<u8>) {
        let data = STANDARD.decode(image).unwrap();
        let mut reader = png::Decoder::new(data.as_slice()).read_info().unwrap();
        let mut pixels = vec![0; reader.output_buffer_size()];
        let info = reader.next_frame(&mut pixels).unwrap();
        (info.width, info.height, pixels)
    }

    #[test]
    fn frame_follows_the_last_framebuffer_mapping() {
        let maps = "1000-2000 rw-s 0 00:06 1 /dev/fb0\n2000-3000 rw-s 0 00:06 1 /dev/fb0\n00a00000-00b00000 rw-p 0 00:00 0\n";
        assert_eq!(frame_address(maps), Some(0x00a0_0000 + FRAME_OFFSET));
    }

    #[test]
    fn halving_averages_blocks() {
        let white = [255u8, 255, 255, 255];
        let black = [0u8, 0, 0, 255];
        let frame = [white, black, black, white].concat();
        assert_eq!(halve(&grey(&frame), 2, 2), vec![127]);
    }

    #[test]
    fn a_part_holds_the_right_pixels() {
        // Each pixel carries its column, so a cut can be checked
        let page = Page::new((0..200 * 100).map(|i| (i % 200) as u8).collect(), 200, 100);
        let part = page.part(50.0, 10.0, 60.0, 40.0).unwrap();
        let (width, height, pixels) = decode(&page.png(Some(part)).unwrap());
        assert_eq!((width, height), (60, 40));
        assert_eq!((pixels[0], pixels[59], pixels[60]), (50, 109, 50));
        let (width, height, _) = decode(&page.png(None).unwrap());
        assert_eq!((width, height), (100, 50));
    }

    #[test]
    fn parts_are_kept_inside_the_page() {
        let page = Page::new(vec![0; 200 * 100], 200, 100);
        assert_eq!(page.part(-30.0, -5.0, 100.0, 300.0), Some(Part { left: 0, top: 0, width: 70, height: 100 }));
        assert!(page.part(10.0, 10.0, 30.0, 80.0).is_none());
        assert!(page.part(190.0, 10.0, 100.0, 80.0).is_none());
        assert!(page.part(f64::NAN, 10.0, 80.0, 80.0).is_none());
    }

    #[test]
    fn large_parts_are_halved() {
        let page = Page::new(vec![9; WIDTH * HEIGHT], WIDTH, HEIGHT);
        let part = page.part(0.0, 0.0, 1000.0, 1000.0).unwrap();
        let (width, height, _) = decode(&page.png(Some(part)).unwrap());
        assert_eq!((width, height), (500, 500));
    }
}
