impl Now {
    #[inline(always)]
    fn execute<const LXA_MASK: u8>(&mut self, op: u8, bus: &mut Window<impl Registers>) -> Option<()> {
        match op {
            0x00 => { return None; }
            0x01 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x02 => { return None; }
            0x03 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x04 => { let addr = u16::from(self.fetch(bus)); bus.load(addr); }
            0x05 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x06 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x07 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x08 => { bus.idle(); self.push(bus, self.status() | 0x30); }
            0x09 => { let d = self.fetch(bus); self.a = self.nz(self.a | d); }
            0x0a => { bus.idle(); let old = self.a; let d = self.nz(old << 1); self.set_carry(old >= 128); self.a = d; }
            0x0b => { let d = self.fetch(bus); self.a = self.nz(self.a & d); self.set_carry(self.a >= 128); }
            0x0c => { let addr = self.absolute(bus); bus.load(addr); }
            0x0d => { let addr = self.absolute(bus); let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x0e => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x0f => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x10 => { self.branch(bus, !self.negative())?; }
            0x11 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x12 => { return None; }
            0x13 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x14 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0x15 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x16 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x17 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x18 => { bus.idle(); self.set_carry(false); match bus.next() { 0x69 => { self.fetch(bus); let d = self.fetch(bus); self.adc(d); } 0x65 => { self.fetch(bus); let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.adc(d); } _ => {} } }
            0x19 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x1a => { bus.idle(); }
            0x1b => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x1c => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0x1d => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.a = self.nz(self.a | d); }
            0x1e => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x1f => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old << 1); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a | d); }
            0x20 => { let lo = self.fetch(bus); bus.read(self.stack())?; self.push_pc(bus); self.pc = u16::from_le_bytes([lo, bus.read(self.pc)?]); }
            0x21 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x22 => { return None; }
            0x23 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x24 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.bit(d); let taken = match bus.next() { 0x10 => !self.negative(), 0x50 => !self.overflow(), 0x70 => self.overflow(), 0xf0 => self.zero(), 0xd0 => !self.zero(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0x25 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x26 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x27 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x28 => { bus.unmask()?; self.begin_pull(bus); self.pull_status(bus); }
            0x29 => { let d = self.fetch(bus); self.a = self.nz(self.a & d); let taken = match bus.next() { 0xf0 => self.zero(), 0xd0 => !self.zero(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0x2a => { bus.idle(); let old = self.a; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); self.a = d; }
            0x2b => { let d = self.fetch(bus); self.a = self.nz(self.a & d); self.set_carry(self.a >= 128); }
            0x2c => { let addr = self.absolute(bus); let d = bus.load(addr); self.bit(d); let taken = match bus.next() { 0x10 => !self.negative(), 0x50 => !self.overflow(), 0x70 => self.overflow(), 0xf0 => self.zero(), 0xd0 => !self.zero(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0x2d => { let addr = self.absolute(bus); let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x2e => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x2f => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x30 => { self.branch(bus, self.negative())?; }
            0x31 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x32 => { return None; }
            0x33 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x34 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0x35 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x36 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x37 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x38 => { bus.idle(); self.set_carry(true); match bus.next() { 0xe9 => { self.fetch(bus); let d = self.fetch(bus); self.adc(!d); } 0xe5 => { self.fetch(bus); let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.adc(!d); } _ => {} } }
            0x39 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x3a => { bus.idle(); }
            0x3b => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x3c => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0x3d => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.a = self.nz(self.a & d); }
            0x3e => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?;  }
            0x3f => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old << 1) | self.c); self.set_carry(old >= 128); bus.write(addr, d)?; self.a = self.nz(self.a & d); }
            0x40 => { bus.unmask()?; self.begin_pull(bus); self.pull_status(bus); self.pull_pc(bus); }
            0x41 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x42 => { return None; }
            0x43 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x44 => { let addr = u16::from(self.fetch(bus)); bus.load(addr); }
            0x45 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x46 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x47 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x48 => { bus.idle(); self.push(bus, self.a); }
            0x49 => { let d = self.fetch(bus); self.a = self.nz(self.a ^ d); }
            0x4a => { bus.idle(); let old = self.a; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); self.a = d; }
            0x4b => { let d = self.fetch(bus); self.set_carry(self.a & d & 1 != 0); self.a = self.nz((self.a & d) >> 1); }
            0x4c => { let target = self.absolute(bus); self.jump(bus, target); }
            0x4d => { let addr = self.absolute(bus); let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x4e => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x4f => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x50 => { self.branch(bus, !self.overflow())?; }
            0x51 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x52 => { return None; }
            0x53 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x54 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0x55 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x56 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x57 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x58 => { bus.unmask()?; bus.idle(); self.flag(4, false); }
            0x59 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x5a => { bus.idle(); }
            0x5b => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x5c => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0x5d => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.a = self.nz(self.a ^ d); }
            0x5e => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x5f => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old >> 1); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.a = self.nz(self.a ^ d); }
            0x60 => { self.begin_pull(bus); self.pull_pc(bus); self.land(bus)?; }
            0x61 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.adc(d); }
            0x62 => { return None; }
            0x63 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x64 => { let addr = u16::from(self.fetch(bus)); bus.load(addr); }
            0x65 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.adc(d); }
            0x66 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x67 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x68 => { self.begin_pull(bus); let d = self.pull(bus); self.a = self.nz(d); }
            0x69 => { let d = self.fetch(bus); self.adc(d); }
            0x6a => { bus.idle(); let old = self.a; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); self.a = d; }
            0x6b => { let d = self.fetch(bus); let mask = self.a & d; self.a = self.nz((mask >> 1) | (self.c << 7)); self.set_overflow((mask ^ self.a) & 0x40 != 0); self.set_carry(self.a & 0x40 != 0); }
            0x6c => { let ptr = self.absolute(bus); let hi = Self::wrong_page(ptr, ptr.wrapping_add(1)); self.pc = u16::from_le_bytes([bus.read(ptr)?, bus.read(hi)?]); }
            0x6d => { let addr = self.absolute(bus); let d = bus.load(addr); self.adc(d); }
            0x6e => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x6f => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x70 => { self.branch(bus, self.overflow())?; }
            0x71 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.adc(d); }
            0x72 => { return None; }
            0x73 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x74 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0x75 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.adc(d); }
            0x76 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x77 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x78 => { bus.idle(); self.flag(4, true); }
            0x79 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.adc(d); }
            0x7a => { bus.idle(); }
            0x7b => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x7c => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0x7d => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.adc(d); }
            0x7e => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?;  }
            0x7f => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz((old >> 1) | (self.c << 7)); self.set_carry(old & 1 != 0); bus.write(addr, d)?; self.adc(d); }
            0x80 => { self.fetch(bus); }
            0x81 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); bus.store(addr, self.a); }
            0x82 => { self.fetch(bus); }
            0x83 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); bus.store(addr, self.a & self.x); }
            0x84 => { let addr = u16::from(self.fetch(bus)); bus.store(addr, self.y); }
            0x85 => { let addr = u16::from(self.fetch(bus)); bus.store(addr, self.a); }
            0x86 => { let addr = u16::from(self.fetch(bus)); bus.store(addr, self.x); }
            0x87 => { let addr = u16::from(self.fetch(bus)); bus.store(addr, self.a & self.x); }
            0x88 => { bus.idle(); self.y = self.nz(self.y.wrapping_sub(1)); let taken = match bus.next() { 0xd0 => !self.zero(), 0x10 => !self.negative(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0x89 => { self.fetch(bus); }
            0x8a => { bus.idle(); self.a = self.nz(self.x); }
            0x8b => { let d = self.fetch(bus); self.a = self.nz((self.a | 0xee) & self.x & d); }
            0x8c => { let addr = self.absolute(bus); bus.store(addr, self.y); }
            0x8d => { let addr = self.absolute(bus); bus.store(addr, self.a); }
            0x8e => { let addr = self.absolute(bus); bus.store(addr, self.x); }
            0x8f => { let addr = self.absolute(bus); bus.store(addr, self.a & self.x); }
            0x90 => { self.branch(bus, !self.carry())?; }
            0x91 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; bus.store(addr, self.a); }
            0x92 => { return None; }
            0x93 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let data = self.a & self.x; Self::store_high(bus, base, self.y, data)?; }
            0x94 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.store(addr, self.y); }
            0x95 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.store(addr, self.a); }
            0x96 => { let addr = u16::from(self.indexed_zp(bus, self.y)); bus.store(addr, self.x); }
            0x97 => { let addr = u16::from(self.indexed_zp(bus, self.y)); bus.store(addr, self.a & self.x); }
            0x98 => { bus.idle(); self.a = self.nz(self.y); }
            0x99 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; bus.store(addr, self.a); }
            0x9a => { bus.idle(); self.sp = self.x; }
            0x9b => { let base = self.absolute(bus); let data = self.a & self.x; self.sp = data; Self::store_high(bus, base, self.y, data)?; }
            0x9c => { let base = self.absolute(bus); let data = self.y; Self::store_high(bus, base, self.x, data)?; }
            0x9d => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; bus.store(addr, self.a); }
            0x9e => { let base = self.absolute(bus); let data = self.x; Self::store_high(bus, base, self.y, data)?; }
            0x9f => { let base = self.absolute(bus); let data = self.a & self.x; Self::store_high(bus, base, self.y, data)?; }
            0xa0 => { let d = self.fetch(bus); self.y = self.nz(d); }
            0xa1 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.a = self.nz(d); }
            0xa2 => { let d = self.fetch(bus); self.x = self.nz(d); }
            0xa3 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xa4 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.y = self.nz(d); }
            0xa5 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.a = self.nz(d); }
            0xa6 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.x = self.nz(d); }
            0xa7 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xa8 => { bus.idle(); self.y = self.nz(self.a); }
            0xa9 => { let d = self.fetch(bus); self.a = self.nz(d); }
            0xaa => { bus.idle(); self.x = self.nz(self.a); }
            0xab => { let d = self.fetch(bus); self.a = self.nz((self.a | LXA_MASK) & d); self.x = self.a; }
            0xac => { let addr = self.absolute(bus); let d = bus.load(addr); self.y = self.nz(d); }
            0xad => { let addr = self.absolute(bus); let d = bus.load(addr); self.a = self.nz(d); }
            0xae => { let addr = self.absolute(bus); let d = bus.load(addr); self.x = self.nz(d); }
            0xaf => { let addr = self.absolute(bus); let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xb0 => { self.branch(bus, self.carry())?; }
            0xb1 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(d); }
            0xb2 => { return None; }
            0xb3 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xb4 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.y = self.nz(d); }
            0xb5 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.a = self.nz(d); }
            0xb6 => { let addr = u16::from(self.indexed_zp(bus, self.y)); let d = bus.load(addr); self.x = self.nz(d); }
            0xb7 => { let addr = u16::from(self.indexed_zp(bus, self.y)); let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xb8 => { bus.idle(); self.set_overflow(false); }
            0xb9 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(d); }
            0xba => { bus.idle(); self.x = self.nz(self.sp); }
            0xbb => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(self.sp & d); self.x = self.a; self.sp = self.a; }
            0xbc => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.y = self.nz(d); }
            0xbd => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.a = self.nz(d); }
            0xbe => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.x = self.nz(d); }
            0xbf => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.a = self.nz(d); self.x = d; }
            0xc0 => { let d = self.fetch(bus); self.compare(self.y, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xc1 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xc2 => { self.fetch(bus); }
            0xc3 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xc4 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.compare(self.y, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xc5 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xc6 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?;  }
            0xc7 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xc8 => { bus.idle(); self.y = self.nz(self.y.wrapping_add(1)); let taken = match bus.next() { 0xd0 => !self.zero(), 0x10 => !self.negative(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xc9 => { let d = self.fetch(bus); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xca => { bus.idle(); self.x = self.nz(self.x.wrapping_sub(1)); let taken = match bus.next() { 0xd0 => !self.zero(), 0x10 => !self.negative(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xcb => { let d = self.fetch(bus); let lhs = self.a & self.x; self.compare(lhs, d); self.x = lhs.wrapping_sub(d); }
            0xcc => { let addr = self.absolute(bus); let d = bus.load(addr); self.compare(self.y, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xcd => { let addr = self.absolute(bus); let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xce => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?;  }
            0xcf => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xd0 => { self.branch(bus, !self.zero())?; }
            0xd1 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xd2 => { return None; }
            0xd3 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xd4 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0xd5 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xd6 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?;  }
            0xd7 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xd8 => { bus.idle(); self.flag(8, false); }
            0xd9 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xda => { bus.idle(); }
            0xdb => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xdc => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0xdd => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.compare(self.a, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xde => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?;  }
            0xdf => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_sub(1)); bus.write(addr, d)?; self.compare(self.a, d); }
            0xe0 => { let d = self.fetch(bus); self.compare(self.x, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xe1 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let d = bus.load(addr); self.adc(!d); }
            0xe2 => { self.fetch(bus); }
            0xe3 => { let ptr = self.indexed_zp(bus, self.x); let addr = Self::indirect(bus, ptr); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xe4 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.compare(self.x, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xe5 => { let addr = u16::from(self.fetch(bus)); let d = bus.load(addr); self.adc(!d); }
            0xe6 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?;  }
            0xe7 => { let addr = u16::from(self.fetch(bus)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xe8 => { bus.idle(); self.x = self.nz(self.x.wrapping_add(1)); let taken = match bus.next() { 0xd0 => !self.zero(), 0x10 => !self.negative(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xe9 => { let d = self.fetch(bus); self.adc(!d); }
            0xea => { bus.idle(); }
            0xeb => { let d = self.fetch(bus); self.adc(!d); }
            0xec => { let addr = self.absolute(bus); let d = bus.load(addr); self.compare(self.x, d); let taken = match bus.next() { 0xd0 => !self.zero(), 0xf0 => self.zero(), 0x90 => !self.carry(), 0xb0 => self.carry(), _ => return Some(()) }; self.short_branch(bus, taken); }
            0xed => { let addr = self.absolute(bus); let d = bus.load(addr); self.adc(!d); }
            0xee => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?;  }
            0xef => { let addr = self.absolute(bus); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xf0 => { self.branch(bus, self.zero())?; }
            0xf1 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.adc(!d); }
            0xf2 => { return None; }
            0xf3 => { let ptr = self.fetch(bus); let base = Self::indirect(bus, ptr); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xf4 => { let addr = u16::from(self.indexed_zp(bus, self.x)); bus.load(addr); }
            0xf5 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let d = bus.load(addr); self.adc(!d); }
            0xf6 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?;  }
            0xf7 => { let addr = u16::from(self.indexed_zp(bus, self.x)); let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xf8 => { bus.idle(); self.flag(8, true); }
            0xf9 => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, false)?; let d = bus.load(addr); self.adc(!d); }
            0xfa => { bus.idle(); }
            0xfb => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.y, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
            0xfc => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; bus.load(addr); }
            0xfd => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, false)?; let d = bus.load(addr); self.adc(!d); }
            0xfe => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?;  }
            0xff => { let base = self.absolute(bus); let addr = Self::indexed(bus, base, self.x, true)?; let old = bus.read(addr)?; bus.write(addr, old)?; let d = self.nz(old.wrapping_add(1)); bus.write(addr, d)?; self.adc(!d); }
        }
        Some(())
    }
}
