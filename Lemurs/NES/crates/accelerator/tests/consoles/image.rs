//! Synthetic `.fds` images. See https://www.nesdev.org/wiki/FDS_disk_format.
pub const SIDE: usize = 65500;

pub struct File {
    pub id: u8,
    pub name: &'static str,
    pub address: u16,
    /// 0 is for the program, 1 and 2 go to the picture processor.
    pub kind: u8,
    pub data: Vec<u8>,
}

/// One side. Files up to this id load when the disk starts.
pub fn side(number: u8, boot_id: u8, files: &[File]) -> Vec<u8> {
    let mut out = vec![1];
    out.extend(b"*NINTENDO-HVC*");
    out.push(0xff);
    out.extend(b"LMR ");
    out.extend([0, number, 0, 0, 0, boot_id]);
    out.extend([0xff; 5]);
    // The dates and the numbers of the disk writer stay zero.
    out.resize(56, 0);
    out.extend([2, files.len() as u8]);
    for (i, file) in files.iter().enumerate() {
        out.extend([3, i as u8, file.id]);
        out.extend(format!("{:8}", file.name).bytes());
        out.extend(file.address.to_le_bytes());
        out.extend((file.data.len() as u16).to_le_bytes());
        out.extend([file.kind, 4]);
        out.extend(&file.data);
    }
    assert!(out.len() <= SIDE);
    out.resize(SIDE, 0);
    out
}

pub fn disk(sides: &[Vec<u8>]) -> Vec<u8> {
    let mut out = b"FDS\x1a".to_vec();
    out.push(sides.len() as u8);
    out.resize(16, 0);
    out.extend(sides.concat());
    out
}

/// The data of a file on a side, in the order of the disk.
pub fn file(image: &[u8], side: usize, number: usize) -> Vec<u8> {
    let side = &image[16 + side * SIDE..][..SIDE];
    let mut at = 58;
    for _ in 0..number {
        at += 17 + usize::from(u16::from_le_bytes([side[at + 13], side[at + 14]]));
    }
    assert_eq!(side[at], 3, "no header for file {number}");
    let size = usize::from(u16::from_le_bytes([side[at + 13], side[at + 14]]));
    side[at + 17..at + 17 + size].to_vec()
}
