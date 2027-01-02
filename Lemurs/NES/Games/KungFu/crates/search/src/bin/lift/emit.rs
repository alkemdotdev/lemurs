//! Lower operands to data accesses and explicit 2A03 expressions. Fetches
//! remain visible on the bus even when the operand is a known constant.
use super::{Instruction, Program, opcode::Mode};
use std::fmt::Write;

// Recover unsigned predicates only when the producer and consumer are
// adjacent in the same block. Preserve the flags and the single operand
// read even if later code uses them again.
fn comparison(ins: &Instruction, next: &Instruction) -> Option<(&'static str, &'static str)> {
    let lhs = match ins.op {
        "CMP" => "m->a",
        "CPX" => "m->x",
        "CPY" => "m->y",
        _ => return None,
    };
    let relation = match next.op {
        "BEQ" => "==",
        "BNE" => "!=",
        "BCC" => "<",
        "BCS" => ">=",
        _ => return None,
    };
    Some((lhs, relation))
}

impl Program {
    fn name(&self, address: u16) -> String {
        self.names
            .get(&address)
            .cloned()
            .unwrap_or_else(|| format!("0x{address:04X}"))
    }

    pub fn source(&self) -> String {
        let mut out = format!(
            "/* MIT notice for adapted map labels only\n{}*/\n{}",
            include_str!("../../../../../Decomp/GhostDog.LICENSE"),
            include_str!("runtime.c")
        );
        for (address, name) in &self.names {
            writeln!(out, "enum {{ {name} = 0x{address:04X} }};").unwrap();
        }
        out.push_str("\nenum Exit kungfu_block(Cpu *m) {\n    switch (m->pc) {\n");
        for block in &self.blocks {
            let entry = self.name(block[0].pc);
            writeln!(out, "\n    case {entry}: {{").unwrap();
            let pair = match block.as_slice() {
                [.., a, b] => comparison(a, b),
                _ => None,
            };
            for (i, &ins) in block.iter().enumerate() {
                let predicate = if i + 2 >= block.len() { pair } else { None };
                self.statement(ins, predicate, &mut out);
            }
            let last = block.last().unwrap();
            if !last.ends_block() {
                writeln!(
                    out,
                    "        return leave(m, {}, Fallthrough);",
                    self.name(last.next())
                )
                .unwrap();
            }
            out.push_str("    }\n");
        }
        out.push_str("\n    default: return Unmapped;\n    }\n}\n");
        out
    }

    fn statement(&self, ins: Instruction, predicate: Option<(&str, &str)>, out: &mut String) {
        let Instruction {
            pc,
            op,
            mode,
            operand,
        } = ins;
        let base = self.name(operand);
        let next = self.name(ins.next());
        // Implied instructions prefetch the following byte. JSR defers
        // the high operand read until both stack writes have completed.
        let fetches = if op == "JSR" { 2 } else { mode.width().max(2) };
        write!(out, "        fetch(m, 0x{pc:04X}, {fetches});  ").unwrap();
        if mode == Mode::Rel {
            let condition = match op {
                "BEQ" => "m->p & Zero",
                "BNE" => "!(m->p & Zero)",
                "BCS" => "m->p & Carry",
                "BCC" => "!(m->p & Carry)",
                "BMI" => "m->p & Negative",
                "BPL" => "!(m->p & Negative)",
                "BVS" => "m->p & Overflow",
                "BVC" => "!(m->p & Overflow)",
                _ => unreachable!(),
            };
            let condition = match predicate {
                Some((lhs, relation)) => format!("{lhs} {relation} rhs"),
                None => condition.to_owned(),
            };
            let target = self.name(ins.target().unwrap());
            writeln!(out, "if ({condition}) return branch(m, {next}, {target});").unwrap();
            writeln!(out, "        return leave(m, {next}, Fallthrough);").unwrap();
            return;
        }

        let writes = matches!(
            op,
            "STA" | "STX" | "STY" | "INC" | "DEC" | "ASL" | "LSR" | "ROL" | "ROR"
        );
        let address = match mode {
            Mode::Zp | Mode::Abs => base.clone(),
            Mode::ZpX => format!("zp_index(m, {base}, m->x)"),
            Mode::ZpY => format!("zp_index(m, {base}, m->y)"),
            Mode::AbsX => format!("indexed(m, {base}, m->x, {writes})"),
            Mode::AbsY => format!("indexed(m, {base}, m->y, {writes})"),
            Mode::IndX => format!("pointer(m, zp_index(m, {base}, m->x))"),
            Mode::IndY => format!("indexed(m, pointer(m, {base}), m->y, {writes})"),
            _ => String::new(),
        };
        let value = if mode == Mode::Imm {
            format!("0x{operand:02X}")
        } else {
            format!("read8(m, {address})")
        };
        if let Some((lhs, _)) = predicate {
            writeln!(out, "Byte rhs = {value}; compare(m, {lhs}, rhs);").unwrap();
            return;
        }
        let statement = match op {
            "LDA" => format!("m->a = nz(m, {value});"),
            "LDX" => format!("m->x = nz(m, {value});"),
            "LDY" => format!("m->y = nz(m, {value});"),
            "STA" => format!("write8(m, {address}, m->a);"),
            "STX" => format!("write8(m, {address}, m->x);"),
            "STY" => format!("write8(m, {address}, m->y);"),
            "AND" => format!("m->a = nz(m, m->a & {value});"),
            "ORA" => format!("m->a = nz(m, m->a | {value});"),
            "EOR" => format!("m->a = nz(m, m->a ^ {value});"),
            "ADC" => format!("m->a = add_carry(m, {value});"),
            "SBC" => format!("m->a = add_carry(m, (Byte)~{value});"),
            "BIT" => format!("bit_test(m, {value});"),
            "CMP" => format!("compare(m, m->a, {value});"),
            "CPX" => format!("compare(m, m->x, {value});"),
            "CPY" => format!("compare(m, m->y, {value});"),
            "INC"|"DEC"|"ASL"|"LSR"|"ROL"|"ROR" => {
                let old = if mode == Mode::Acc {"m->a"} else {"old"};
                let result = match op {
                    "INC" => format!("nz(m, {old} + 1)"),
                    "DEC" => format!("nz(m, {old} - 1)"),
                    "ASL"|"ROL" => format!("shift_left(m, {old}, {})", op == "ROL"),
                    _ => format!("shift_right(m, {old}, {})", op == "ROR"),
                };
                if mode == Mode::Acc {
                    format!("m->a = {result};")
                } else {
                    format!("{{ Word at = {address}; Byte old = modify(m, at); write8(m, at, {result}); }}")
                }
            }
            "INX" => "m->x = nz(m, m->x + 1);".into(),
            "DEX" => "m->x = nz(m, m->x - 1);".into(),
            "INY" => "m->y = nz(m, m->y + 1);".into(),
            "DEY" => "m->y = nz(m, m->y - 1);".into(),
            "TAX" => "m->x = nz(m, m->a);".into(),
            "TAY" => "m->y = nz(m, m->a);".into(),
            "TSX" => "m->x = nz(m, m->sp);".into(),
            "TXA" => "m->a = nz(m, m->x);".into(),
            "TYA" => "m->a = nz(m, m->y);".into(),
            "TXS" => "m->sp = m->x;".into(),
            "CLC" => "m->p &= ~Carry;".into(),
            "SEC" => "m->p |= Carry;".into(),
            "CLD" => "m->p &= ~Decimal;".into(),
            "SED" => "m->p |= Decimal;".into(),
            "CLI" => "m->p &= ~IrqMask;".into(),
            "SEI" => "m->p |= IrqMask;".into(),
            "CLV" => "m->p &= ~Overflow;".into(),
            "NOP" => String::new(),
            "PHA" => "push(m, m->a);".into(),
            "PHP" => "push(m, m->p | 0x30);".into(),
            "PLA" => "read8(m, 0x100 + m->sp); m->a = nz(m, pull(m));".into(),
            "PLP" => "read8(m, 0x100 + m->sp); pull_flags(m);".into(),
            "JMP" if mode == Mode::Ind => format!("return leave(m, pointer(m, {base}), Indirect);"),
            "JMP" => format!("return leave(m, {base}, Jump);"),
            "JSR" => {
                let ret = pc.wrapping_add(2);
                format!("read8(m, 0x100 + m->sp); push_pc(m, 0x{ret:04X}); read8(m, 0x{ret:04X});\n        return leave(m, {base}, Call); /* resumes at {next} unless redirected */")
            }
            "RTS" => "read8(m, 0x100 + m->sp); m->pc = pull_pc(m);\n        read8(m, m->pc++); return SubReturn;".into(),
            "RTI" => "read8(m, 0x100 + m->sp); pull_flags(m);\n        return leave(m, pull_pc(m), IrqReturn);".into(),
            "BRK" => format!("push_pc(m, 0x{:04X}); push(m, m->p | 0x30); m->p |= IrqMask;\n        return leave(m, pointer(m, 0xFFFE), Break);", pc.wrapping_add(2)),
            _ => unreachable!("opcode table only includes official instructions"),
        };
        writeln!(out, "{statement}").unwrap();
    }
}
