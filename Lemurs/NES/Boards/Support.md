# NES mapper numbers that Lemurs runs

**TL;DR** Lean and both Rust engines run 504 mapper numbers with the submappers listed here.

An [NES 2.0 header](https://www.nesdev.org/wiki/NES_2.0) names a mapper and a submapper.
An old iNES header means submapper 0. Each link opens the page that the board follows.
The [guide](README.md) explains how to read and add a description. Where the page
names no registers, [these notes](Evidence.md) say what we know instead.

| Mapper | Submappers | Board | Rests on | Beyond banks |
| ---: | --- | --- | --- | --- |
| 0 | 0 | [NROM](https://www.nesdev.org/wiki/NROM) | its page |  |
| 1 | 0, 1, 2, 4 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 1 | 3 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 1 | 5 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 1 | 7 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 2 | 0, 1 | [UxROM](https://www.nesdev.org/wiki/UxROM) | its page |  |
| 2 | 2 | [UxROM](https://www.nesdev.org/wiki/UxROM) | its page | bus conflicts |
| 3 | 0, 2 | [CNROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts |
| 3 | 1 | [CNROM](https://www.nesdev.org/wiki/CNROM) | its page |  |
| 3 | 3 | [CNROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts |
| 4 | 0 | [TxROM (MMC3)](https://www.nesdev.org/wiki/MMC3) | its page | interrupt |
| 4 | 1 | [HKROM (MMC6)](https://www.nesdev.org/wiki/MMC6) | its page | interrupt, readable registers |
| 4 | 2 | [TxROM (MMC3)](https://www.nesdev.org/wiki/MMC3) | its page | interrupt |
| 4 | 3 | [TxROM (MMC3)](https://www.nesdev.org/wiki/MMC3) | its page | interrupt |
| 4 | 4 | [TxROM (MMC3)](https://www.nesdev.org/wiki/MMC3) | its page | interrupt |
| 4 | 5 | [T9552](https://www.nesdev.org/wiki/T9552) | its page | interrupt |
| 5 | 0 | [ExROM (MMC5)](https://www.nesdev.org/wiki/MMC5) | its page | interrupt, sound, readable registers, reset |
| 6 | 0 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 1 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 2 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 3 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 4 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 5 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 6 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 6 | 7 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 7 | 0, 1 | [AxROM](https://www.nesdev.org/wiki/AxROM) | its page |  |
| 7 | 2 | [AxROM](https://www.nesdev.org/wiki/AxROM) | its page | bus conflicts |
| 8 | 0 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 9 | 0 | [PxROM (MMC2)](https://www.nesdev.org/wiki/MMC2) | its page |  |
| 10 | 0 | [FxROM (MMC4)](https://www.nesdev.org/wiki/MMC4) | its page |  |
| 11 | 0, 1 | [Color Dreams](https://www.nesdev.org/wiki/Color_Dreams) | its page |  |
| 11 | 2 | [Color Dreams](https://www.nesdev.org/wiki/Color_Dreams) | its page | bus conflicts |
| 12 | 0 | [SL-5020B](https://www.nesdev.org/wiki/INES_Mapper_012) | its page | interrupt, readable registers |
| 12 | 1 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 13 | 0 | [CPROM](https://www.nesdev.org/wiki/CPROM) | its page | bus conflicts |
| 14 | 0 | [SL-1632](https://www.nesdev.org/wiki/INES_Mapper_014) | its page | interrupt |
| 15 | 0 | [K-1029](https://www.nesdev.org/wiki/INES_Mapper_015) | its page | reset |
| 16 | 0 | [Bandai FCG or LZ93D50](https://www.nesdev.org/wiki/INES_Mapper_016) | its page | interrupt, serial memory, readable registers |
| 16 | 1 | [Bandai LZ93D50](https://www.nesdev.org/wiki/INES_Mapper_159) | its page | interrupt, serial memory, readable registers |
| 16 | 2 | [Bandai Datach](https://www.nesdev.org/wiki/INES_Mapper_157) | its page | interrupt, serial memory, readable registers |
| 16 | 3 | [Bandai LZ93D50 with RAM](https://www.nesdev.org/wiki/INES_Mapper_153) | its page | interrupt |
| 16 | 4 | [Bandai FCG](https://www.nesdev.org/wiki/INES_Mapper_016) | its page | interrupt |
| 16 | 5 | [Bandai LZ93D50](https://www.nesdev.org/wiki/INES_Mapper_016) | its page | interrupt, serial memory, readable registers |
| 17 | 0 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 17 | 1 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 17 | 2 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 17 | 3 | [Super Magic Card](https://www.nesdev.org/wiki/Super_Magic_Card) | its page | interrupt, readable registers |
| 18 | 0 | [Jaleco SS 88006](https://www.nesdev.org/wiki/INES_Mapper_018) | its page | interrupt |
| 19 | 0 | [Namco 129/163](https://www.nesdev.org/wiki/INES_Mapper_019) | its page | interrupt, sound, readable registers |
| 19 | 1, 2 | [Namco 129/163](https://www.nesdev.org/wiki/INES_Mapper_019) | its page | interrupt, sound, readable registers |
| 19 | 3 | [Namco 129/163](https://www.nesdev.org/wiki/INES_Mapper_019) | its page | interrupt, sound, readable registers |
| 19 | 4 | [Namco 129/163](https://www.nesdev.org/wiki/INES_Mapper_019) | its page | interrupt, sound, readable registers |
| 19 | 5 | [Namco 129/163](https://www.nesdev.org/wiki/INES_Mapper_019) | its page | interrupt, sound, readable registers |
| 20 | 0 | [Famicom Disk System](https://www.nesdev.org/wiki/Family_Computer_Disk_System) | its page | interrupt, sound, readable registers |
| 21 | 0 | [VRC2 or VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 21 | 1 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 21 | 2 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 22 | 0 | [VRC2](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | readable registers |
| 23 | 0 | [VRC2 or VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt, readable registers |
| 23 | 1 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 23 | 2 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 23 | 3 | [VRC2](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | readable registers |
| 24 | 0 | [VRC6](https://www.nesdev.org/wiki/VRC6) | its page | interrupt, sound |
| 25 | 0 | [VRC2 or VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 25 | 1 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 25 | 2 | [VRC4](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | interrupt |
| 25 | 3 | [VRC2](https://www.nesdev.org/wiki/VRC2_and_VRC4) | its page | readable registers |
| 26 | 0 | [VRC6](https://www.nesdev.org/wiki/VRC6) | its page | interrupt, sound |
| 27 | 0 | [Mi Hun Che](https://www.nesdev.org/wiki/INES_Mapper_027) | its page |  |
| 28 | 0 | [Action 53](https://www.nesdev.org/wiki/Action_53_mapper) | its page |  |
| 29 | 0 | [RET-CUFROM](https://www.nesdev.org/wiki/INES_Mapper_029) | its page |  |
| 30 | 0 | [UNROM 512](https://www.nesdev.org/wiki/UNROM_512) | its page |  |
| 30 | 1 | [UNROM 512](https://www.nesdev.org/wiki/UNROM_512) | its page |  |
| 30 | 2 | [UNROM 512](https://www.nesdev.org/wiki/UNROM_512) | its page | bus conflicts |
| 30 | 3 | [UNROM 512](https://www.nesdev.org/wiki/UNROM_512) | its page |  |
| 30 | 4 | [UNROM 512](https://www.nesdev.org/wiki/UNROM_512) | its page |  |
| 31 | 0 | [NSF subset](https://www.nesdev.org/wiki/INES_Mapper_031) | its page |  |
| 32 | 0 | [Irem G-101](https://www.nesdev.org/wiki/INES_Mapper_032) | its page |  |
| 32 | 1 | [Irem G-101](https://www.nesdev.org/wiki/INES_Mapper_032) | its page |  |
| 33 | 0 | [Taito TC0190](https://www.nesdev.org/wiki/INES_Mapper_033) | its page |  |
| 34 | 0 | [BNROM or NINA-001](https://www.nesdev.org/wiki/INES_Mapper_034) | its page |  |
| 34 | 1 | [NINA-001](https://www.nesdev.org/wiki/INES_Mapper_034) | its page |  |
| 34 | 2 | [BNROM](https://www.nesdev.org/wiki/INES_Mapper_034) | its page | bus conflicts |
| 35 | 0 | [J.Y. Company ASIC](https://www.nesdev.org/wiki/J.Y._Company_ASIC) | its page | interrupt, readable registers |
| 36 | 0 | [TXC 01-22000-400](https://www.nesdev.org/wiki/INES_Mapper_36) | its page | readable registers |
| 37 | 0 | [PAL-ZZ](https://www.nesdev.org/wiki/INES_Mapper_037) | its page | interrupt, reset |
| 38 | 0 | [Bit Corp. PCI556](https://www.nesdev.org/wiki/INES_Mapper_038) | its page |  |
| 39 | 0 | [BxROM with work RAM](https://www.nesdev.org/wiki/INES_Mapper_241) | its page | readable registers, reset |
| 40 | 0 | [NTDEC 2722](https://www.nesdev.org/wiki/INES_Mapper_040) | its page | interrupt, reset |
| 40 | 1 | [NTDEC 2752](https://www.nesdev.org/wiki/INES_Mapper_040) | its page | interrupt, reset |
| 41 | 0 | [Caltron 6-in-1](https://www.nesdev.org/wiki/INES_Mapper_041) | its page | bus conflicts, reset |
| 42 | 0 | [Mario Baby](https://www.nesdev.org/wiki/INES_Mapper_042) | its page | interrupt |
| 42 | 2 | [AC-08](https://forums.nesdev.org/viewtopic.php?t=20049) | its page |  |
| 43 | 0 | [TONY-I and YS-612](https://www.nesdev.org/wiki/INES_Mapper_043) | its page | interrupt |
| 44 | 0 | [Super Big 7-in-1](https://www.nesdev.org/wiki/INES_Mapper_044) | its page | interrupt, reset |
| 45 | 0 | [GA23C](https://www.nesdev.org/wiki/INES_Mapper_045) | its page | interrupt, readable registers, reset |
| 46 | 0 | [Rumble Station](https://www.nesdev.org/wiki/INES_Mapper_046) | its page | reset |
| 47 | 0 | [NES-QJ](https://www.nesdev.org/wiki/INES_Mapper_047) | its page | interrupt, reset |
| 48 | 0 | [Taito TC0690](https://www.nesdev.org/wiki/INES_Mapper_048) | its page | interrupt |
| 48 | 1 | [Taito TC0690](https://www.nesdev.org/wiki/INES_Mapper_048) | its page | interrupt |
| 49 | 0 | [Super HIK 4-in-1](https://www.nesdev.org/wiki/INES_Mapper_049) | its page | interrupt, reset |
| 50 | 0 | [761214](https://www.nesdev.org/wiki/INES_Mapper_050) | its page | interrupt |
| 51 | 0 | [11-in-1 Ball Games](https://forums.nesdev.org/viewtopic.php?t=18393) | its page | reset |
| 51 | 1 | [11-in-1 Ball Games](https://forums.nesdev.org/viewtopic.php?t=18393) | its page | reset |
| 52 | 0 | [Realtec 8213](https://www.nesdev.org/wiki/INES_Mapper_052) | its page | interrupt, reset |
| 52 | 13 | [Realtec 8213](https://www.nesdev.org/wiki/INES_Mapper_052) | its page | interrupt, reset |
| 52 | 14 | [Realtec 8213](https://www.nesdev.org/wiki/INES_Mapper_052) | its page | interrupt, reset |
| 53 | 0 | [Supervision 16-in-1](https://www.nesdev.org/wiki/INES_Mapper_053) | its page | reset |
| 54 | 0 | [Novel Diamond and 21-in-1](https://www.nesdev.org/wiki/INES_Mapper_201) | its page |  |
| 55 | 0 | [BTL-MARIO1-MALEE2](https://www.nesdev.org/wiki/INES_Mapper_055) | its page |  |
| 56 | 0 | [KS202 with 1 KiB pattern banks](https://www.nesdev.org/wiki/INES_Mapper_056) | its page | interrupt |
| 57 | 0 | [GK 47-in-1](https://www.nesdev.org/wiki/INES_Mapper_057) | its page |  |
| 58 | 0 | [WQ1806 B](https://www.nesdev.org/wiki/INES_Mapper_058) | its page |  |
| 59 | 0 | [BMC-T3H53](https://www.nesdev.org/wiki/INES_Mapper_059) | its page | readable registers, reset |
| 60 | 0 | [Reset Based 4-in-1](https://www.nesdev.org/wiki/INES_Mapper_060) | its page | reset |
| 61 | 0 | [NTDEC 0324 and GS-2017](https://www.nesdev.org/wiki/INES_Mapper_061) | its page |  |
| 61 | 1 | [NTDEC BS-N032](https://www.nesdev.org/wiki/INES_Mapper_061) | its page |  |
| 62 | 0 | [Super 700-in-1](https://www.nesdev.org/wiki/INES_Mapper_062) | its page |  |
| 63 | 0 | [TH2291-3](https://www.nesdev.org/wiki/INES_Mapper_063) | its page | reset |
| 63 | 1 | [82AB](https://www.nesdev.org/wiki/INES_Mapper_063) | its page | reset |
| 64 | 0 | [800032 (RAMBO-1)](https://www.nesdev.org/wiki/RAMBO-1) | its page | interrupt |
| 65 | 0 | [Irem H3001](https://www.nesdev.org/wiki/INES_Mapper_065) | its page | interrupt |
| 66 | 0 | [GxROM](https://www.nesdev.org/wiki/GxROM) | its page | bus conflicts |
| 67 | 0 | [Sunsoft-3](https://www.nesdev.org/wiki/INES_Mapper_067) | its page | interrupt |
| 68 | 0 | [Sunsoft-4](https://www.nesdev.org/wiki/INES_Mapper_068) | its page |  |
| 68 | 1 | [Sunsoft-4 with a second cartridge](https://www.nesdev.org/wiki/INES_Mapper_068) | its page | readable registers |
| 69 | 0 | [Sunsoft FME-7/5A/5B](https://www.nesdev.org/wiki/Sunsoft_FME-7) | its page | interrupt, sound |
| 70 | 0 | [Bandai 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_070) | its page | bus conflicts |
| 71 | 0 | [Camerica BF9093](https://www.nesdev.org/wiki/INES_Mapper_071) | its page |  |
| 71 | 1 | [Camerica BF9097](https://www.nesdev.org/wiki/INES_Mapper_071) | its page |  |
| 72 | 0 | [Jaleco JF-17](https://www.nesdev.org/wiki/INES_Mapper_072) | its page | bus conflicts |
| 73 | 0 | [VRC3](https://www.nesdev.org/wiki/VRC3) | its page | interrupt |
| 74 | 0 | [Waixing MMC3 with pattern RAM](https://www.nesdev.org/wiki/INES_Mapper_074) | its page | interrupt |
| 75 | 0 | [VRC1](https://www.nesdev.org/wiki/VRC1) | its page |  |
| 76 | 0 | [NAMCOT-3446](https://www.nesdev.org/wiki/INES_Mapper_076) | its page |  |
| 77 | 0 | [Irem 74161/74138](https://www.nesdev.org/wiki/INES_Mapper_077) | its page | bus conflicts |
| 78 | 0 | [Irem and Jaleco 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_078) | its page | bus conflicts |
| 78 | 1 | [Irem and Jaleco 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_078) | its page | bus conflicts |
| 78 | 2 | [Irem and Jaleco 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_078) | its page | bus conflicts |
| 78 | 3 | [Irem and Jaleco 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_078) | its page | bus conflicts |
| 79 | 0 | [NINA-03/06](https://www.nesdev.org/wiki/NINA-003-006) | its page |  |
| 80 | 0 | [Taito X1-005](https://www.nesdev.org/wiki/Taito_X1-005) | its page | readable registers |
| 81 | 0 | [N715021](https://www.nesdev.org/wiki/INES_Mapper_081) | its page |  |
| 82 | 0 | [Taito X1-017](https://www.nesdev.org/wiki/Taito_X1-017) | its page | interrupt, readable registers |
| 83 | 0 | [Cony](https://www.nesdev.org/wiki/INES_Mapper_083) | its page | interrupt, readable registers |
| 83 | 1 | [Cony NC-24](https://www.nesdev.org/wiki/INES_Mapper_083) | its page | interrupt, readable registers |
| 83 | 2 | [Cony N-C88-1603](https://www.nesdev.org/wiki/INES_Mapper_083) | its page | interrupt, readable registers |
| 83 | 3 | [Cony N-C44](https://www.nesdev.org/wiki/INES_Mapper_083) | its page | interrupt, readable registers |
| 85 | 0 | [VRC7](https://www.nesdev.org/wiki/VRC7) | its page | interrupt, sound |
| 85 | 1 | [VRC7](https://www.nesdev.org/wiki/VRC7) | its page | interrupt |
| 85 | 2 | [VRC7](https://www.nesdev.org/wiki/VRC7) | its page | interrupt, sound |
| 86 | 0 | [Jaleco JF-13](https://www.nesdev.org/wiki/INES_Mapper_086) | its page |  |
| 86 | 1 | [LH12](https://forums.nesdev.org/viewtopic.php?t=762&start=60) | its page |  |
| 87 | 0 | [Jaleco J87](https://www.nesdev.org/wiki/INES_Mapper_087) | its page |  |
| 88 | 0 | [NAMCOT-3433](https://www.nesdev.org/wiki/INES_Mapper_088) | its page |  |
| 89 | 0 | [Sunsoft-2 on Sunsoft-3](https://www.nesdev.org/wiki/INES_Mapper_089) | its page | bus conflicts |
| 90 | 0 | [J.Y. Company ASIC](https://www.nesdev.org/wiki/J.Y._Company_ASIC) | its page | interrupt, readable registers |
| 91 | 0 | [JY830623C and YY840238C](https://www.nesdev.org/wiki/INES_Mapper_091) | its page | interrupt, reset |
| 91 | 1 | [EJ-006-1](https://www.nesdev.org/wiki/INES_Mapper_091) | its page | interrupt |
| 92 | 0 | [Jaleco JF-19](https://www.nesdev.org/wiki/INES_Mapper_092) | its page | bus conflicts |
| 93 | 0 | [Sunsoft-2 on Sunsoft-3R](https://www.nesdev.org/wiki/INES_Mapper_093) | its page | bus conflicts |
| 94 | 0 | [HVC-UN1ROM](https://www.nesdev.org/wiki/INES_Mapper_094) | its page | bus conflicts |
| 95 | 0 | [NAMCOT-3425](https://www.nesdev.org/wiki/INES_Mapper_095) | its page |  |
| 96 | 0 | [Bandai Oeka Kids](https://www.nesdev.org/wiki/INES_Mapper_096) | its page | bus conflicts |
| 97 | 0 | [Irem TAM-S1](https://www.nesdev.org/wiki/INES_Mapper_097) | its page |  |
| 99 | 0 | [Vs. System mainboard](https://www.nesdev.org/wiki/INES_Mapper_099) | its page |  |
| 100 | 0 | [Nesticle MMC3](https://www.nesdev.org/wiki/INES_Mapper_100) | its page | interrupt |
| 101 | 0 | [Jaleco J87](https://www.nesdev.org/wiki/INES_Mapper_101) | its page |  |
| 102 | 0 | [DripGame](https://www.nesdev.org/wiki/UNIF/UNL-DripGame) | its page | interrupt, readable registers |
| 103 | 0 | [LH30](https://www.nesdev.org/wiki/INES_Mapper_103) | its page |  |
| 104 | 0 | [Pegasus 5 in 1](https://www.nesdev.org/wiki/INES_Mapper_104) | its page |  |
| 105 | 0 | [NES-EVENT](https://www.nesdev.org/wiki/NES-EVENT) | its page | interrupt, reset |
| 106 | 0 | [Super Mario Bros. 3 (discrete)](https://www.nesdev.org/wiki/INES_Mapper_106) | its page | interrupt |
| 107 | 0 | [Magicseries](https://www.nesdev.org/wiki/INES_Mapper_107) | its page |  |
| 108 | 0 | [DH-08 and UNL-BB](https://www.nesdev.org/wiki/INES_Mapper_108) | its page |  |
| 108 | 1 | [DH-08 and UNL-BB](https://www.nesdev.org/wiki/INES_Mapper_108) | its page |  |
| 108 | 2 | [DH-08 and UNL-BB](https://www.nesdev.org/wiki/INES_Mapper_108) | its page |  |
| 108 | 3 | [DH-08 and UNL-BB](https://www.nesdev.org/wiki/INES_Mapper_108) | its page |  |
| 108 | 4 | [DH-08 and UNL-BB](https://www.nesdev.org/wiki/INES_Mapper_108) | its page |  |
| 109 | 0 | [Sachen 8259D](https://www.nesdev.org/wiki/INES_Mapper_137) | its page |  |
| 110 | 0 | [Sachen SA-020A (74LS374N)](https://www.nesdev.org/wiki/INES_Mapper_243) | its page | readable registers |
| 111 | 0 | [GTROM](https://www.nesdev.org/wiki/GTROM) | its page | readable registers |
| 112 | 0 | [NTDEC 112](https://www.nesdev.org/wiki/INES_Mapper_112) | its page |  |
| 113 | 0 | [HES NTD-8](https://www.nesdev.org/wiki/INES_Mapper_113) | its page |  |
| 114 | 0 | [SuperGame MMC3](https://www.nesdev.org/wiki/INES_Mapper_114) | its page | interrupt |
| 114 | 1 | [SuperGame MMC3](https://www.nesdev.org/wiki/INES_Mapper_114) | its page | interrupt |
| 115 | 0 | [SFC-02B](https://www.nesdev.org/wiki/INES_Mapper_115) | its page | interrupt, readable registers |
| 116 | 0 | [SOMARI-P](https://www.nesdev.org/wiki/INES_Mapper_116) | its page | interrupt |
| 116 | 1 | [SOMARI-P](https://www.nesdev.org/wiki/INES_Mapper_116) | its page | interrupt |
| 116 | 2 | [SOMARI-P](https://www.nesdev.org/wiki/INES_Mapper_116) | its page | interrupt |
| 116 | 3 | [SOMARI-P (5-in-1)](https://www.nesdev.org/wiki/INES_Mapper_116) | its page | interrupt, reset |
| 117 | 0 | [Future Media](https://www.nesdev.org/wiki/INES_Mapper_117) | its page | interrupt |
| 118 | 0 | [TxSROM](https://www.nesdev.org/wiki/INES_Mapper_118) | its page | interrupt |
| 119 | 0 | [TQROM](https://www.nesdev.org/wiki/INES_Mapper_119) | its page | interrupt |
| 120 | 0 | [LH15](https://www.nesdev.org/wiki/INES_Mapper_120) | its page |  |
| 121 | 0 | [Kasheng A9711 and A9713](https://www.nesdev.org/wiki/INES_Mapper_121) | its page | interrupt, readable registers |
| 122 | 0 | [JY043](https://www.nesdev.org/wiki/INES_Mapper_122) | its page |  |
| 123 | 0 | [Kasheng H2288](https://www.nesdev.org/wiki/INES_Mapper_123) | its page | interrupt |
| 125 | 0 | [LH32](https://www.nesdev.org/wiki/INES_Mapper_125) | its page |  |
| 126 | 0 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 126 | 1 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 126 | 2 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 127 | 0 | [Fine Studio](https://www.nesdev.org/wiki/NES_2.0_Mapper_417) | its page | interrupt |
| 128 | 0 | [BMC-T-262](https://www.nesdev.org/wiki/NES_2.0_Mapper_265) | its page | reset |
| 129 | 0 | [WQ1806 B](https://www.nesdev.org/wiki/INES_Mapper_058) | its page |  |
| 130 | 0 | [12-IN-1 (NS03)](https://www.nesdev.org/wiki/NES_2.0_Mapper_331) | its page |  |
| 131 | 0 | [JC-016-2](https://www.nesdev.org/wiki/INES_Mapper_205) | its page | interrupt, reset |
| 132 | 0 | [TXC 01-22211-100](https://www.nesdev.org/wiki/INES_Mapper_132) | its page | readable registers |
| 133 | 0 | [SA-72008](https://www.nesdev.org/wiki/INES_Mapper_133) | its page |  |
| 134 | 0 | [T4A54A](https://www.nesdev.org/wiki/INES_Mapper_134) | its page | interrupt, readable registers, reset |
| 135 | 0 | [Sachen 8259A](https://www.nesdev.org/wiki/Sachen_8259) | its page |  |
| 136 | 0 | [Sachen 3011](https://www.nesdev.org/wiki/INES_Mapper_136) | its page | readable registers |
| 137 | 0 | [Sachen 8259D](https://www.nesdev.org/wiki/INES_Mapper_137) | its page |  |
| 138 | 0 | [Sachen 8259B](https://www.nesdev.org/wiki/Sachen_8259) | its page |  |
| 139 | 0 | [Sachen 8259C](https://www.nesdev.org/wiki/Sachen_8259) | its page |  |
| 140 | 0 | [Jaleco JF-11, JF-14](https://www.nesdev.org/wiki/INES_Mapper_140) | its page |  |
| 141 | 0 | [Sachen 8259A](https://www.nesdev.org/wiki/Sachen_8259) | its page |  |
| 142 | 0 | [UNL-KS7032](https://www.nesdev.org/wiki/INES_Mapper_142) | its page | interrupt |
| 143 | 0 | [Sachen NROM with protection](https://www.nesdev.org/wiki/INES_Mapper_143) | its page | readable registers |
| 144 | 0 | [Color Dreams 50282](https://www.nesdev.org/wiki/INES_Mapper_144) | its page |  |
| 145 | 0 | [SA-72007](https://www.nesdev.org/wiki/INES_Mapper_145) | its page |  |
| 146 | 0 | [NINA-03/06](https://www.nesdev.org/wiki/NINA-003-006) | its page |  |
| 147 | 0 | [Sachen 3012/3018](https://www.nesdev.org/wiki/INES_Mapper_147) | its page | readable registers |
| 148 | 0 | [SA-008-A, Tengen 800008](https://www.nesdev.org/wiki/INES_Mapper_148) | its page | bus conflicts |
| 149 | 0 | [SA-0036](https://www.nesdev.org/wiki/INES_Mapper_149) | its page | bus conflicts |
| 150 | 0 | [Sachen SA-015 (74LS374N)](https://www.nesdev.org/wiki/INES_Mapper_150) | its page | readable registers |
| 151 | 0 | [VRC1](https://www.nesdev.org/wiki/VRC1) | its page |  |
| 152 | 0 | [Bandai 74161/7432](https://www.nesdev.org/wiki/INES_Mapper_152) | its page | bus conflicts |
| 153 | 0 | [Bandai LZ93D50 with RAM](https://www.nesdev.org/wiki/INES_Mapper_153) | its page | interrupt |
| 154 | 0 | [NAMCOT-3453](https://www.nesdev.org/wiki/INES_Mapper_154) | its page |  |
| 155 | 0 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 155 | 5 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 155 | 7 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 156 | 0 | [DIS23C01](https://www.nesdev.org/wiki/INES_Mapper_156) | its page |  |
| 157 | 0 | [Bandai Datach](https://www.nesdev.org/wiki/INES_Mapper_157) | its page | interrupt, serial memory, readable registers |
| 158 | 0 | [800037 (RAMBO-1)](https://www.nesdev.org/wiki/RAMBO-1) | its page | interrupt |
| 159 | 0 | [Bandai LZ93D50](https://www.nesdev.org/wiki/INES_Mapper_159) | its page | interrupt, serial memory, readable registers |
| 160 | 0 | [J.Y. Company ASIC](https://www.nesdev.org/wiki/J.Y._Company_ASIC) | its page | interrupt, readable registers |
| 161 | 0 | [SxROM (MMC1)](https://www.nesdev.org/wiki/MMC1) | its page |  |
| 162 | 0 | [Waixing FS304](https://www.nesdev.org/wiki/INES_Mapper_162) | its page | reset |
| 163 | 0, 1 | [Nanjing FC-001](https://www.nesdev.org/wiki/INES_Mapper_163) | its page | readable registers, reset |
| 164 | 0 | [Dongda PEC-9588](https://www.nesdev.org/wiki/INES_Mapper_164) | its page | readable registers, reset |
| 165 | 0 | [MMC3 with MMC2 latches](https://www.nesdev.org/wiki/INES_Mapper_165) | its page | interrupt |
| 166 | 0 | [Subor computer](https://www.nesdev.org/wiki/INES_Mapper_167) | its page |  |
| 167 | 0 | [Subor computer](https://www.nesdev.org/wiki/INES_Mapper_167) | its page |  |
| 168 | 0 | [Racermate Challenge 2](https://www.nesdev.org/wiki/INES_Mapper_168) | its page | interrupt |
| 170 | 0 | [Shiko Game Syu](https://www.nesdev.org/wiki/INES_Mapper_170) | its page | readable registers |
| 171 | 0 | [JY043](https://www.nesdev.org/wiki/INES_Mapper_122) | its page |  |
| 172 | 0 | [Super Mega P-4070](https://www.nesdev.org/wiki/INES_Mapper_172) | its page | readable registers |
| 173 | 0 | [Idea-Tek ET-xx](https://www.nesdev.org/wiki/INES_Mapper_173) | its page | readable registers |
| 174 | 0 | [NTDEC 5-in-1](https://www.nesdev.org/wiki/INES_Mapper_174) | its page |  |
| 175 | 0 | [Kaiser KS-7022](https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/kaiser.cpp) | several emulators | readable registers, reset |
| 176 | 0 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 176 | 1 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 176 | 2 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 176 | 3 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 176 | 4 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 176 | 5 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 177 | 0 | [Hengge Dianzi](https://www.nesdev.org/wiki/INES_Mapper_177) | its page | readable registers, reset |
| 177 | 1 | [Hengge Dianzi](https://www.nesdev.org/wiki/INES_Mapper_177) | its page | readable registers, reset |
| 178 | 0 | [Waixing FS305](https://www.nesdev.org/wiki/INES_Mapper_178) | its page | reset |
| 178 | 1 | [Waixing FS305](https://www.nesdev.org/wiki/INES_Mapper_178) | its page | readable registers, reset |
| 178 | 2 | [Waixing FS305](https://www.nesdev.org/wiki/INES_Mapper_178) | its page | readable registers, reset |
| 178 | 3 | [Waixing FS305](https://www.nesdev.org/wiki/INES_Mapper_178) | its page | readable registers, reset |
| 179 | 0 | [8025 enhanced MMC3](https://www.nesdev.org/wiki/INES_Mapper_176) | its page | interrupt, reset |
| 180 | 0 | [UNROM with 74HC08](https://www.nesdev.org/wiki/INES_Mapper_180) | its page | bus conflicts |
| 181 | 0 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/INES_Mapper_181) | its page | bus conflicts, reset |
| 182 | 0 | [SuperGame MMC3](https://www.nesdev.org/wiki/INES_Mapper_114) | its page | interrupt |
| 182 | 1 | [SuperGame MMC3](https://www.nesdev.org/wiki/INES_Mapper_114) | its page | interrupt |
| 183 | 0 | [Shui Guan Pipe](https://www.nesdev.org/wiki/INES_Mapper_183) | its page | interrupt |
| 184 | 0 | [Sunsoft-1](https://www.nesdev.org/wiki/INES_Mapper_184) | its page |  |
| 185 | 0 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts, reset |
| 185 | 4 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts, reset |
| 185 | 5 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts, reset |
| 185 | 6 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts, reset |
| 185 | 7 | [CNROM with a keyed pattern ROM](https://www.nesdev.org/wiki/CNROM) | its page | bus conflicts, reset |
| 187 | 0 | [Kasheng A98402](https://www.nesdev.org/wiki/INES_Mapper_187) | its page | interrupt, readable registers |
| 188 | 0 | [Karaoke Studio](https://www.nesdev.org/wiki/INES_Mapper_188) | its page | bus conflicts, readable registers |
| 189 | 0 | [TXC 01-22017-000](https://www.nesdev.org/wiki/INES_Mapper_189) | its page | interrupt |
| 190 | 0 | [Zemina Magic Kid Googoo](https://www.nesdev.org/wiki/INES_Mapper_190) | its page |  |
| 191 | 0 | [Xianfeng 4-in-1](https://www.nesdev.org/wiki/INES_Mapper_191) | its page | interrupt |
| 191 | 1 | [Xianfeng 4-in-1](https://www.nesdev.org/wiki/INES_Mapper_191) | its page | interrupt |
| 192 | 0 | [Waixing MMC3 with pattern RAM](https://www.nesdev.org/wiki/INES_Mapper_192) | its page | interrupt |
| 193 | 0 | [NTDEC TC-112](https://www.nesdev.org/wiki/INES_Mapper_193) | its page |  |
| 194 | 0 | [Waixing MMC3 with pattern RAM](https://www.nesdev.org/wiki/INES_Mapper_194) | its page | interrupt |
| 195 | 0 | [FS303](https://www.nesdev.org/wiki/INES_Mapper_195) | its page | interrupt |
| 196 | 0 | [MRCM](https://www.nesdev.org/wiki/INES_Mapper_196) | its page | interrupt |
| 196 | 1 | [MRCM](https://www.nesdev.org/wiki/INES_Mapper_196) | its page | interrupt |
| 196 | 2 | [MRCM](https://www.nesdev.org/wiki/INES_Mapper_196) | its page | interrupt |
| 196 | 3 | [MRCM](https://www.nesdev.org/wiki/INES_Mapper_196) | its page | interrupt |
| 197 | 0 | [MMC3 with 2 KiB and 4 KiB pattern banks](https://www.nesdev.org/wiki/INES_Mapper_197) | its page | interrupt |
| 197 | 1 | [MMC3 with 2 KiB and 4 KiB pattern banks](https://www.nesdev.org/wiki/INES_Mapper_197) | its page | interrupt |
| 197 | 2 | [MMC3 with 2 KiB and 4 KiB pattern banks](https://www.nesdev.org/wiki/INES_Mapper_197) | its page | interrupt |
| 197 | 3 | [MMC3 with 2 KiB and 4 KiB pattern banks](https://www.nesdev.org/wiki/INES_Mapper_197) | its page | interrupt |
| 198 | 0 | [Xianfeng 640 KiB](https://www.nesdev.org/wiki/INES_Mapper_198) | its page | interrupt |
| 199 | 0 | [FS309](https://www.nesdev.org/wiki/INES_Mapper_199) | its page | interrupt |
| 200 | 0 | [MG109](https://www.nesdev.org/wiki/INES_Mapper_200) | its page |  |
| 200 | 1 | [MG109](https://www.nesdev.org/wiki/INES_Mapper_200) | its page |  |
| 201 | 0 | [Novel Diamond and 21-in-1](https://www.nesdev.org/wiki/INES_Mapper_201) | its page |  |
| 202 | 0 | [150-in-1](https://www.nesdev.org/wiki/INES_Mapper_202) | its page |  |
| 203 | 0 | [35-in-1](https://www.nesdev.org/wiki/INES_Mapper_203) | its page |  |
| 204 | 0 | [64-in-1](https://www.nesdev.org/wiki/INES_Mapper_204) | its page |  |
| 205 | 0 | [JC-016-2](https://www.nesdev.org/wiki/INES_Mapper_205) | its page | interrupt, reset |
| 206 | 0 | [DxROM (Namco 108)](https://www.nesdev.org/wiki/INES_Mapper_206) | its page |  |
| 206 | 1 | [DxROM (Namco 108)](https://www.nesdev.org/wiki/INES_Mapper_206) | its page |  |
| 207 | 0 | [Taito X1-005](https://www.nesdev.org/wiki/Taito_X1-005) | its page | readable registers |
| 208 | 0 | [Street Fighter IV](https://www.nesdev.org/wiki/INES_Mapper_208) | its page | interrupt, readable registers |
| 208 | 1 | [JJ-01](https://www.nesdev.org/wiki/INES_Mapper_208) | its page | interrupt |
| 209 | 0 | [J.Y. Company ASIC](https://www.nesdev.org/wiki/J.Y._Company_ASIC) | its page | interrupt, readable registers |
| 210 | 0 | [Namco 175/340](https://www.nesdev.org/wiki/INES_Mapper_210) | its page |  |
| 210 | 1 | [Namco 175/340](https://www.nesdev.org/wiki/INES_Mapper_210) | its page |  |
| 210 | 2 | [Namco 175/340](https://www.nesdev.org/wiki/INES_Mapper_210) | its page |  |
| 211 | 0 | [J.Y. Company ASIC](https://www.nesdev.org/wiki/J.Y._Company_ASIC) | its page | interrupt, readable registers |
| 212 | 0 | [Super HiK 300-in-1](https://www.nesdev.org/wiki/INES_Mapper_212) | its page | readable registers |
| 213 | 0 | [WQ1806 B](https://www.nesdev.org/wiki/INES_Mapper_058) | its page |  |
| 214 | 0 | [Super Gun 20-in-1](https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/multigame.cpp) | several emulators | reset |
| 215 | 0 | [UNL-8237](https://www.nesdev.org/wiki/INES_Mapper_215) | its page | interrupt, reset |
| 215 | 1 | [UNL-8237A](https://www.nesdev.org/wiki/INES_Mapper_215) | its page | interrupt, reset |
| 216 | 0 | [Bonza](https://www.nesdev.org/wiki/INES_Mapper_216) | its page | readable registers |
| 217 | 0 | [500-in-1](https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/multigame.cpp) | several emulators | reset |
| 218 | 0 | [Magic Floor](https://www.nesdev.org/wiki/INES_Mapper_218) | its page |  |
| 219 | 0 | [Kasheng A9461](https://www.nesdev.org/wiki/INES_Mapper_219) | its page | interrupt |
| 221 | 0 | [NTDEC N625092](https://www.nesdev.org/wiki/INES_Mapper_221) | its page |  |
| 222 | 0 | [CTC-31](https://www.nesdev.org/wiki/INES_Mapper_222) | its page | interrupt, readable registers |
| 222 | 1 | [CTC-31](https://www.nesdev.org/wiki/INES_Mapper_222) | its page | interrupt, readable registers |
| 222 | 2 | [Super Bros. 8](https://www.nesdev.org/wiki/INES_Mapper_222) | its page | readable registers |
| 223 | 0 | [FS309](https://www.nesdev.org/wiki/INES_Mapper_199) | its page | interrupt |
| 224 | 0 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 225 | 0 | [ET-4310](https://www.nesdev.org/wiki/INES_Mapper_225) | its page | readable registers |
| 226 | 0 | [Super 42-in-1](https://www.nesdev.org/wiki/INES_Mapper_226) | its page | reset |
| 227 | 0 | [810449-C-A1](https://www.nesdev.org/wiki/INES_Mapper_227) | its page | reset |
| 227 | 1 | [810449-C-A1](https://www.nesdev.org/wiki/INES_Mapper_227) | its page | readable registers, reset |
| 227 | 2 | [810449-C-A1](https://www.nesdev.org/wiki/INES_Mapper_227) | its page | reset |
| 228 | 0 | [Active Enterprises](https://www.nesdev.org/wiki/INES_Mapper_228) | its page | reset |
| 229 | 0 | [31-in-1](https://www.nesdev.org/wiki/INES_Mapper_229) | its page |  |
| 230 | 0 | [22-in-1](https://www.nesdev.org/wiki/INES_Mapper_230) | its page | reset |
| 231 | 0 | [20-in-1](https://www.nesdev.org/wiki/INES_Mapper_231) | its page |  |
| 232 | 0 | [Camerica BF9096](https://www.nesdev.org/wiki/INES_Mapper_232) | its page |  |
| 232 | 1 | [Aladdin Deck Enhancer](https://www.nesdev.org/wiki/INES_Mapper_232) | its page |  |
| 233 | 0 | [42-in-1](https://www.nesdev.org/wiki/INES_Mapper_233) | its page | reset |
| 234 | 0 | [Maxi 15](https://www.nesdev.org/wiki/INES_Mapper_234) | its page | bus conflicts, readable registers, reset |
| 235 | 0 | [Golden Game](https://www.nesdev.org/wiki/INES_Mapper_235) | its page | reset |
| 236 | 0 | [Realtec 8031](https://www.nesdev.org/wiki/INES_Mapper_236) | its page | readable registers |
| 237 | 0 | [Teletubbies 420-in-1](https://www.nesdev.org/wiki/INES_Mapper_237) | its page | readable registers, reset |
| 238 | 0 | [Contra Fighter](https://www.nesdev.org/wiki/INES_Mapper_238) | its program | interrupt, readable registers |
| 240 | 0 | [C&E 240](https://www.nesdev.org/wiki/INES_Mapper_240) | its page |  |
| 241 | 0 | [BxROM with work RAM](https://www.nesdev.org/wiki/INES_Mapper_241) | its page | readable registers, reset |
| 242 | 0 | [Waixing 43272 and ET-113](https://www.nesdev.org/wiki/INES_Mapper_242) | its page | readable registers, reset |
| 243 | 0 | [Sachen SA-020A (74LS374N)](https://www.nesdev.org/wiki/INES_Mapper_243) | its page | readable registers |
| 244 | 0 | [C&E Decathlon](https://www.nesdev.org/wiki/INES_Mapper_244) | its page |  |
| 245 | 0 | [F003](https://www.nesdev.org/wiki/INES_Mapper_245) | its page | interrupt |
| 246 | 0 | [G0151-1](https://www.nesdev.org/wiki/INES_Mapper_246) | its page | readable registers |
| 248 | 0 | [SFC-02B](https://www.nesdev.org/wiki/INES_Mapper_115) | its page | interrupt, readable registers |
| 249 | 0 | [T9552](https://www.nesdev.org/wiki/T9552) | its page | interrupt |
| 250 | 0 | [Nitra](https://www.nesdev.org/wiki/INES_Mapper_250) | its page | interrupt |
| 251 | 0 | [GA23C](https://www.nesdev.org/wiki/INES_Mapper_045) | its page | interrupt, readable registers, reset |
| 252 | 0 | [Waixing VRC4 with pattern RAM](https://www.nesdev.org/wiki/INES_Mapper_252) | its page | interrupt |
| 253 | 0 | [Waixing VRC4 with pattern RAM](https://www.nesdev.org/wiki/INES_Mapper_253) | its page | interrupt |
| 254 | 0 | [Pikachu Y2K](https://www.nesdev.org/wiki/INES_Mapper_254) | its page | interrupt, readable registers, reset |
| 255 | 0 | [ET-4310](https://www.nesdev.org/wiki/INES_Mapper_255) | its page |  |
| 256 | 0 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 256 | 1 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 256 | 2 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 256 | 3 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 256 | 4 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 256 | 5 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_256) | its page | interrupt |
| 257 | 0, 2 | [PEC-586](https://www.nesdev.org/wiki/NES_2.0_Mapper_257) | its page | readable registers |
| 258 | 0 | [158B](https://www.nesdev.org/wiki/NES_2.0_Mapper_258) | its page | interrupt, readable registers, reset |
| 259 | 0 | [F-15](https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/mmc3_clones.cpp) | several emulators | interrupt |
| 260 | 0 | [HP10xx](https://www.nesdev.org/wiki/NES_2.0_Mapper_260) | its page | interrupt, readable registers |
| 261 | 0 | [810544-C-A1](https://www.nesdev.org/wiki/NES_2.0_Mapper_261) | its page |  |
| 262 | 0 | [SHERO](https://www.nesdev.org/wiki/NES_2.0_Mapper_262) | its page | interrupt, readable registers |
| 263 | 0 | [KOF97](https://www.nesdev.org/wiki/NES_2.0_Mapper_263) | its page | interrupt |
| 264 | 0 | [Cony NC-14](https://www.nesdev.org/wiki/INES_Mapper_083) | its page | interrupt, readable registers |
| 265 | 0 | [BMC-T-262](https://www.nesdev.org/wiki/NES_2.0_Mapper_265) | its page | reset |
| 266 | 0 | [City Fighter IV](https://www.nesdev.org/wiki/NES_2.0_Mapper_266) | its page | interrupt |
| 267 | 0 | [JY-119](https://www.nesdev.org/wiki/NES_2.0_Mapper_267) | its page | interrupt |
| 268 | 0 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 1 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 2 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 3 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 4 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 5 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 6 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 7 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 8 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 9 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 10 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 268 | 11 | [AA6023 (COOLBOY)](https://www.nesdev.org/wiki/NES_2.0_Mapper_268) | its page | interrupt, reset |
| 269 | 0 | [Games Xplosion 121-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_269) | its page | interrupt |
| 270 | 0 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_270) | its page | interrupt, readable registers |
| 270 | 1 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_270) | its page | interrupt |
| 270 | 2 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_270) | its page | interrupt, readable registers |
| 270 | 3 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_270) | its page | interrupt |
| 271 | 0 | [TXC MGC-026](https://www.nesdev.org/wiki/NES_2.0_Mapper_271) | its page | bus conflicts |
| 272 | 0 | [Boku Dracula-kun (VRC2 and PAL)](https://www.nesdev.org/wiki/NES_2.0_Mapper_272) | its page | interrupt |
| 273 | 0 | [Gremlins 2 (VRC2 and counter)](https://www.nesdev.org/wiki/NES_2.0_Mapper_273) | its page | interrupt |
| 274 | 0 | [80013-B](https://www.nesdev.org/wiki/NES_2.0_Mapper_274) | its page | reset |
| 280 | 0 | [A26-C](https://www.nesdev.org/wiki/NES_2.0_Mapper_280) | one emulator | reset |
| 281 | 0 | [YY841144C](https://www.nesdev.org/wiki/NES_2.0_Mapper_281) | its page | interrupt, readable registers, reset |
| 282 | 0 | [J.Y. 18-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_282) | its page | interrupt, readable registers, reset |
| 283 | 0 | [GS-2004](https://www.nesdev.org/wiki/NES_2.0_Mapper_283) | its page |  |
| 284 | 0 | [DripGame](https://www.nesdev.org/wiki/UNIF/UNL-DripGame) | its page | interrupt, readable registers |
| 285 | 0 | [A65AS](https://www.nesdev.org/wiki/NES_2.0_Mapper_285) | its page |  |
| 285 | 1 | [JY-066](https://www.nesdev.org/wiki/NES_2.0_Mapper_285) | its page |  |
| 286 | 0 | [BS-5](https://www.nesdev.org/wiki/NES_2.0_Mapper_286) | its page |  |
| 287 | 0 | [K-3088 and 411120-C](https://www.nesdev.org/wiki/NES_2.0_Mapper_287) | its page | interrupt |
| 288 | 0 | [GKCX1](https://www.nesdev.org/wiki/NES_2.0_Mapper_288) | its page |  |
| 289 | 0 | [60311C](https://www.nesdev.org/wiki/NES_2.0_Mapper_289) | its page | readable registers |
| 290 | 0 | [NTD-03](https://www.nesdev.org/wiki/NES_2.0_Mapper_290) | its page |  |
| 291 | 0 | [Kasheng 2-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_291) | its page | interrupt |
| 292 | 0 | [BMW8544](https://www.nesdev.org/wiki/NES_2.0_Mapper_292) | its page | interrupt, readable registers |
| 293 | 0 | [NewStar 12-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_293) | its page |  |
| 294 | 0 | [63-1601](https://www.nesdev.org/wiki/NES_2.0_Mapper_294) | its page |  |
| 295 | 0 | [13in1JY110](https://www.nesdev.org/wiki/NES_2.0_Mapper_295) | its page | interrupt, readable registers, reset |
| 296 | 0 | [OneBus](https://www.nesdev.org/wiki/NES_2.0_Mapper_296) | its page | interrupt |
| 297 | 0 | [TXC 01-22110-000](https://www.nesdev.org/wiki/NES_2.0_Mapper_297) | its page |  |
| 298 | 0 | [TF1201](https://www.nesdev.org/wiki/NES_2.0_Mapper_298) | its page | interrupt |
| 299 | 0 | [TXC MGC-023](https://www.nesdev.org/wiki/NES_2.0_Mapper_299) | its page |  |
| 300 | 0 | [190in1](https://www.nesdev.org/wiki/NES_2.0_Mapper_300) | its page |  |
| 301 | 0 | [Waixing 43272 and ET-113](https://www.nesdev.org/wiki/INES_Mapper_242) | its page | readable registers, reset |
| 302 | 0 | [KS-7057](https://www.nesdev.org/wiki/NES_2.0_Mapper_302) | its page |  |
| 303 | 0 | [KS-7017](https://www.nesdev.org/wiki/NES_2.0_Mapper_303) | its page | interrupt, readable registers |
| 304 | 0 | [09-034A](https://www.nesdev.org/wiki/NES_2.0_Mapper_304) | its page | interrupt, readable registers |
| 305 | 0 | [KS-7031](https://www.nesdev.org/wiki/NES_2.0_Mapper_305) | its page |  |
| 306 | 0 | [KS-7016](https://www.nesdev.org/wiki/NES_2.0_Mapper_306) | its page |  |
| 307 | 0 | [KS-7037](https://www.nesdev.org/wiki/NES_2.0_Mapper_307) | its page |  |
| 308 | 0 | [TH2131-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_308) | its page | interrupt |
| 309 | 0 | [LH51](https://www.nesdev.org/wiki/NES_2.0_Mapper_309) | its page |  |
| 310 | 0 | [K-1053](https://www.nesdev.org/wiki/NES_2.0_Mapper_310) | its page | reset |
| 312 | 0 | [KS-7013B](https://www.nesdev.org/wiki/NES_2.0_Mapper_312) | its page |  |
| 313 | 0 | [RESET-TXROM](https://www.nesdev.org/wiki/NES_2.0_Mapper_313) | its page | interrupt, reset |
| 313 | 1 | [RESET-TXROM](https://www.nesdev.org/wiki/NES_2.0_Mapper_313) | its page | interrupt, reset |
| 313 | 2 | [RESET-TXROM](https://www.nesdev.org/wiki/NES_2.0_Mapper_313) | its page | interrupt, reset |
| 313 | 3 | [RESET-TXROM](https://www.nesdev.org/wiki/NES_2.0_Mapper_313) | its page | interrupt, reset |
| 314 | 0 | [PB011003-3x1](https://www.nesdev.org/wiki/NES_2.0_Mapper_314) | its page |  |
| 315 | 0 | [830134C](https://www.nesdev.org/wiki/NES_2.0_Mapper_315) | its page | interrupt |
| 319 | 0 | [HP-898F](https://www.nesdev.org/wiki/NES_2.0_Mapper_319) | its page | readable registers |
| 320 | 0 | [830425C-4391T](https://www.nesdev.org/wiki/NES_2.0_Mapper_320) | its page |  |
| 321 | 0 | [820310-C](https://www.nesdev.org/wiki/NES_2.0_Mapper_321) | its page | interrupt |
| 322 | 0 | [K-3033](https://www.nesdev.org/wiki/NES_2.0_Mapper_322) | its page | interrupt |
| 323 | 0 | [FARID SLROM 8-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_323) | its page | reset |
| 324 | 0 | [FARID UNROM 8-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_324) | its page | bus conflicts, reset |
| 325 | 0 | [MALISB](https://www.nesdev.org/wiki/NES_2.0_Mapper_325) | its page | interrupt |
| 326 | 0 | [Contra (bootleg)](https://www.nesdev.org/wiki/NES_2.0_Mapper_326) | its page |  |
| 327 | 0 | [10-24-C-A1](https://www.nesdev.org/wiki/NES_2.0_Mapper_327) | its page | interrupt |
| 328 | 0 | [RT-01](https://www.nesdev.org/wiki/NES_2.0_Mapper_328) | its page | readable registers |
| 329 | 0 | [Keyboard Transformer](https://www.nesdev.org/wiki/NES_2.0_Mapper_329) | its page | interrupt, readable registers |
| 330 | 0 | [Sangokushi II (bootleg)](https://www.nesdev.org/wiki/NES_2.0_Mapper_330) | its page | interrupt |
| 331 | 0 | [12-IN-1 (NS03)](https://www.nesdev.org/wiki/NES_2.0_Mapper_331) | its page |  |
| 332 | 0 | [WS](https://www.nesdev.org/wiki/NES_2.0_Mapper_332) | its page | reset |
| 333 | 0 | [NEWSTAR-GRM070-8IN1](https://www.nesdev.org/wiki/NES_2.0_Mapper_333) | its page | interrupt |
| 334 | 0 | [5/20-in-1 1993 Copyright](https://www.nesdev.org/wiki/NES_2.0_Mapper_334) | its page | interrupt, readable registers |
| 335 | 0 | [CTC-09](https://www.nesdev.org/wiki/NES_2.0_Mapper_335) | its page |  |
| 336 | 0 | [K-3046](https://www.nesdev.org/wiki/NES_2.0_Mapper_336) | its page |  |
| 336 | 1 | [K-3046](https://www.nesdev.org/wiki/NES_2.0_Mapper_336) | its page |  |
| 336 | 2 | [K-3046](https://www.nesdev.org/wiki/NES_2.0_Mapper_336) | its page |  |
| 337 | 0 | [CTC-12IN1](https://www.nesdev.org/wiki/NES_2.0_Mapper_337) | its page |  |
| 338 | 0 | [SA005-A](https://www.nesdev.org/wiki/NES_2.0_Mapper_338) | its page |  |
| 339 | 0 | [K-3006](https://www.nesdev.org/wiki/NES_2.0_Mapper_339) | its page | interrupt, readable registers |
| 339 | 1 | [K-3006](https://www.nesdev.org/wiki/NES_2.0_Mapper_339) | its page | interrupt, readable registers |
| 339 | 2 | [K-3006](https://www.nesdev.org/wiki/NES_2.0_Mapper_339) | its page | interrupt, readable registers |
| 339 | 3 | [K-3006](https://www.nesdev.org/wiki/NES_2.0_Mapper_339) | its page | interrupt, readable registers |
| 339 | 4 | [K-3006](https://www.nesdev.org/wiki/NES_2.0_Mapper_339) | its page | interrupt, readable registers |
| 340 | 0 | [K-3036](https://www.nesdev.org/wiki/NES_2.0_Mapper_340) | its page |  |
| 341 | 0 | [TJ-03](https://www.nesdev.org/wiki/NES_2.0_Mapper_341) | its page |  |
| 342 | 0 | [COOLGIRL](https://www.nesdev.org/wiki/NES_2.0_Mapper_342) | its page | interrupt, readable registers, reset |
| 344 | 0 | [GN-26](https://www.nesdev.org/wiki/NES_2.0_Mapper_344) | its page | interrupt, reset |
| 345 | 0 | [New Star 6-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_345) | its page | interrupt, reset |
| 346 | 0 | [Kaiser KS-7012](https://www.nesdev.org/wiki/NES_2.0_Mapper_346) | its page | reset |
| 347 | 0 | [Kaiser KS-7030](https://www.nesdev.org/wiki/NES_2.0_Mapper_347) | its page | readable registers, reset |
| 348 | 0 | [830118C](https://www.nesdev.org/wiki/NES_2.0_Mapper_348) | its page | interrupt, reset |
| 349 | 0 | [BMC-G-146](https://www.nesdev.org/wiki/NES_2.0_Mapper_349) | its page | reset |
| 350 | 0 | [BMC-891227](https://www.nesdev.org/wiki/NES_2.0_Mapper_350) | its page | reset |
| 351 | 0 | [Techline XB](https://www.nesdev.org/wiki/NES_2.0_Mapper_351) | its page | interrupt, reset |
| 352 | 0 | [NROM-256 multicart (reset)](https://www.nesdev.org/wiki/NES_2.0_Mapper_352) | its page | reset |
| 353 | 0 | [81-03-05-C](https://www.nesdev.org/wiki/NES_2.0_Mapper_353) | its page | interrupt, reset |
| 354 | 0 | [250-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_354) | its page | reset |
| 354 | 1 | [250-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_354) | its page | reset |
| 355 | 0 | [3D-BLOCK](https://www.nesdev.org/wiki/NES_2.0_Mapper_355) | its page | interrupt, microcontroller |
| 356 | 0 | [JY-208](https://www.nesdev.org/wiki/NES_2.0_Mapper_356) | its page | interrupt, reset |
| 357 | 0 | [Bit Corp. 4602](https://www.nesdev.org/wiki/NES_2.0_Mapper_357) | its page | interrupt, reset |
| 358 | 0 | [YY860606C](https://www.nesdev.org/wiki/NES_2.0_Mapper_358) | its page | interrupt, readable registers, reset |
| 359 | 0 | [SB-5013](https://www.nesdev.org/wiki/NES_2.0_Mapper_359) | its page | interrupt, reset |
| 360 | 0 | [Bit Corp. 31-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_360) | its page |  |
| 361 | 0 | [YY841101C](https://www.nesdev.org/wiki/NES_2.0_Mapper_361) | its page | interrupt, reset |
| 362 | 0 | [830506C](https://www.nesdev.org/wiki/NES_2.0_Mapper_362) | its page | interrupt, reset |
| 363 | 0 | [YY860606C](https://www.nesdev.org/wiki/NES_2.0_Mapper_358) | its page | interrupt, readable registers, reset |
| 364 | 0 | [JY830832C](https://www.nesdev.org/wiki/NES_2.0_Mapper_364) | its page | interrupt, reset |
| 365 | 0 | [Asder PC-95](https://www.nesdev.org/wiki/NES_2.0_Mapper_365) | its page |  |
| 366 | 0 | [GN-45](https://www.nesdev.org/wiki/NES_2.0_Mapper_366) | its page | interrupt, reset |
| 367 | 0 | [7-in-1 (mapper 205 by address)](https://www.nesdev.org/wiki/NES_2.0_Mapper_367) | its page | interrupt, reset |
| 368 | 0 | [YUNG-08](https://www.nesdev.org/wiki/NES_2.0_Mapper_368) | its page | interrupt, readable registers, reset |
| 369 | 0 | [N49C-300](https://www.nesdev.org/wiki/NES_2.0_Mapper_369) | its page | interrupt, reset |
| 370 | 0 | [F600](https://www.nesdev.org/wiki/NES_2.0_Mapper_370) | its page | interrupt, readable registers, reset |
| 371 | 0 | [PEC-586 (Spanish)](https://www.nesdev.org/wiki/NES_2.0_Mapper_371) | its page | readable registers, reset |
| 372 | 0 | [SFC-12](https://www.nesdev.org/wiki/NES_2.0_Mapper_372) | its page | interrupt, reset |
| 373 | 0 | [SFC-13](https://www.nesdev.org/wiki/NES_2.0_Mapper_373) | its page | interrupt, reset |
| 374 | 0 | [JY-022](https://www.nesdev.org/wiki/NES_2.0_Mapper_374) | its page | reset |
| 375 | 0 | [2 MiB multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_375) | its page | reset |
| 376 | 0 | [YY841155C](https://www.nesdev.org/wiki/NES_2.0_Mapper_376) | its page | interrupt, reset |
| 377 | 0 | [JY-111](https://www.nesdev.org/wiki/NES_2.0_Mapper_377) | its page | interrupt, reset |
| 378 | 0 | [8-in-1 (AxROM and UNROM)](https://www.nesdev.org/wiki/NES_2.0_Mapper_378) | its page | reset |
| 379 | 0 | [35BH-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_379) | its page | reset |
| 380 | 0 | [970630C](https://www.nesdev.org/wiki/NES_2.0_Mapper_380) | its page | readable registers, reset |
| 380 | 1 | [KN-35A](https://www.nesdev.org/wiki/NES_2.0_Mapper_380) | its page | reset |
| 381 | 0 | [KN-42](https://www.nesdev.org/wiki/NES_2.0_Mapper_381) | its page | bus conflicts, reset |
| 382 | 0 | [830928C](https://www.nesdev.org/wiki/NES_2.0_Mapper_382) | its page | bus conflicts, reset |
| 383 | 0 | [YY840708C](https://www.nesdev.org/wiki/NES_2.0_Mapper_383) | its page | interrupt, readable registers, reset |
| 384 | 0 | [L1A16](https://www.nesdev.org/wiki/NES_2.0_Mapper_384) | its page | interrupt, reset |
| 385 | 0 | [NTDEC 2779](https://www.nesdev.org/wiki/NES_2.0_Mapper_385) | its page | reset |
| 386 | 0 | [YY860729C](https://www.nesdev.org/wiki/NES_2.0_Mapper_386) | its page | interrupt, readable registers, reset |
| 387 | 0 | [YY850735C](https://www.nesdev.org/wiki/NES_2.0_Mapper_387) | its page | interrupt, readable registers, reset |
| 388 | 0 | [YY841145C](https://www.nesdev.org/wiki/NES_2.0_Mapper_388) | its page | interrupt, readable registers, reset |
| 389 | 0 | [Caltron 9-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_389) | its page | reset |
| 390 | 0 | [Realtec 8031](https://www.nesdev.org/wiki/INES_Mapper_236) | its page | readable registers |
| 391 | 0 | [BS-110](https://www.nesdev.org/wiki/NES_2.0_Mapper_391) | its page | interrupt, reset |
| 392 | 0 | [00202650](https://www.nesdev.org/wiki/NES_2.0_Mapper_392) | its page | interrupt, reset |
| 393 | 0 | [820720C](https://www.nesdev.org/wiki/NES_2.0_Mapper_393) | its page | interrupt, reset |
| 394 | 0 | [HSK007](https://www.nesdev.org/wiki/NES_2.0_Mapper_394) | its page | interrupt, readable registers, reset |
| 394 | 1 | [HSK007](https://www.nesdev.org/wiki/NES_2.0_Mapper_394) | its page | interrupt, readable registers, reset |
| 395 | 0 | [Realtec 8210](https://www.nesdev.org/wiki/NES_2.0_Mapper_395) | its page | interrupt, reset |
| 396 | 0 | [YY850437C](https://www.nesdev.org/wiki/NES_2.0_Mapper_396) | its page | reset |
| 396 | 1 | [YY850437C](https://www.nesdev.org/wiki/NES_2.0_Mapper_396) | its page | reset |
| 396 | 2 | [YY850437C](https://www.nesdev.org/wiki/NES_2.0_Mapper_396) | its page | reset |
| 396 | 3 | [YY850437C](https://www.nesdev.org/wiki/NES_2.0_Mapper_396) | its page | reset |
| 397 | 0 | [JY-082](https://www.nesdev.org/wiki/NES_2.0_Mapper_397) | its page | interrupt, readable registers, reset |
| 398 | 0 | [YY840820C](https://www.nesdev.org/wiki/NES_2.0_Mapper_398) | its page | interrupt, reset |
| 399 | 0 | [BATMAP-000](https://www.nesdev.org/wiki/NES_2.0_Mapper_399) | its page | interrupt |
| 399 | 1 | [BATMAP-000](https://www.nesdev.org/wiki/NES_2.0_Mapper_399) | its page | interrupt |
| 400 | 0 | [retroUSB 8-BIT XMAS 2017](https://www.nesdev.org/wiki/NES_2.0_Mapper_400) | its page | reset |
| 401 | 0 | [KC885](https://www.nesdev.org/wiki/NES_2.0_Mapper_401) | its page | interrupt, reset |
| 402 | 0 | [J-2282](https://www.nesdev.org/wiki/NES_2.0_Mapper_402) | its page | reset |
| 403 | 0 | [89433](https://www.nesdev.org/wiki/NES_2.0_Mapper_403) | its page | reset |
| 404 | 0 | [JY012005](https://www.nesdev.org/wiki/NES_2.0_Mapper_404) | its page | reset |
| 405 | 0 | [UM6578](https://www.nesdev.org/wiki/NES_2.0_Mapper_405) | its page | sound, readable registers, reset |
| 406 | 0 | [Haradius Zero](https://www.nesdev.org/wiki/NES_2.0_Mapper_406) | its page | interrupt |
| 406 | 1 | [Haradius Zero](https://www.nesdev.org/wiki/NES_2.0_Mapper_406) | its page | interrupt |
| 409 | 0 | [retroUSB DPCMcart](https://www.nesdev.org/wiki/NES_2.0_Mapper_409) | its page |  |
| 410 | 0 | [JY-302](https://www.nesdev.org/wiki/NES_2.0_Mapper_410) | its page | interrupt, reset |
| 411 | 0 | [A88S-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_411) | its page | interrupt, reset |
| 412 | 0 | [Intellivision 10-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_412) | its page | interrupt, reset |
| 413 | 0 | [Super Russian Roulette](https://www.nesdev.org/wiki/NES_2.0_Mapper_413) | its page | interrupt, readable registers |
| 414 | 0 | [9999999-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_414) | its page | bus conflicts, reset |
| 415 | 0 | [0353 (Lucky Rabbit)](https://www.nesdev.org/wiki/NES_2.0_Mapper_415) | its page | reset |
| 416 | 0 | [4-in-1 with N-32](https://www.nesdev.org/wiki/NES_2.0_Mapper_416) | its page | interrupt, reset |
| 417 | 0 | [Fine Studio](https://www.nesdev.org/wiki/NES_2.0_Mapper_417) | its page | interrupt |
| 417 | 1 | [Fine Studio](https://www.nesdev.org/wiki/NES_2.0_Mapper_417) | its page | interrupt |
| 418 | 0 | [820106-C (Highway Star)](https://www.nesdev.org/wiki/NES_2.0_Mapper_418) | its page |  |
| 421 | 0 | [SC871115C](https://www.nesdev.org/wiki/NES_2.0_Mapper_421) | several emulators | interrupt, readable registers, reset |
| 422 | 0 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 422 | 1 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 422 | 2 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 428 | 0 | [TF2740](https://github.com/mamedev/mame/blob/a0748c32975b462af947cf19588c40a3b03acc77/src/devices/bus/nes/multigame.cpp) | several emulators | readable registers, reset |
| 429 | 0 | [Milowork FCFC1](https://www.nesdev.org/wiki/NES_2.0_Mapper_429) | its page | reset |
| 429 | 1 | [Milowork FCFC1](https://www.nesdev.org/wiki/NES_2.0_Mapper_429) | its page | reset |
| 429 | 2 | [Milowork FCFC1](https://www.nesdev.org/wiki/NES_2.0_Mapper_429) | its page | bus conflicts, reset |
| 430 | 0 | [831031C](https://www.nesdev.org/wiki/NES_2.0_Mapper_430) | its page | interrupt, reset |
| 431 | 0 | [YY850437C](https://www.nesdev.org/wiki/NES_2.0_Mapper_396) | its page | reset |
| 432 | 0 | [Realtec multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_432) | its page | interrupt, readable registers, reset |
| 432 | 1 | [Realtec multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_432) | its page | interrupt, readable registers, reset |
| 432 | 2 | [Realtec multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_432) | its page | interrupt, readable registers, reset |
| 432 | 3 | [Realtec multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_432) | its page | interrupt, readable registers, reset |
| 432 | 4 | [Realtec multicart](https://www.nesdev.org/wiki/NES_2.0_Mapper_432) | its page | interrupt, readable registers, reset |
| 433 | 0 | [NC-20MB](https://www.nesdev.org/wiki/NES_2.0_Mapper_433) | its page | reset |
| 434 | 0 | [S-009](https://www.nesdev.org/wiki/NES_2.0_Mapper_434) | its page | bus conflicts, reset |
| 435 | 0 | [F-1002](https://www.nesdev.org/wiki/NES_2.0_Mapper_435) | its page | reset |
| 437 | 0 | [NTDEC TH2348](https://www.nesdev.org/wiki/NES_2.0_Mapper_437) | its page | reset |
| 438 | 0 | [K-3071](https://www.nesdev.org/wiki/NES_2.0_Mapper_438) | its page | reset |
| 439 | 0 | [YS2309](https://www.nesdev.org/wiki/NES_2.0_Mapper_439) | its page | reset |
| 441 | 0 | [841026C](https://www.nesdev.org/wiki/NES_2.0_Mapper_441) | its page | interrupt, reset |
| 443 | 0 | [NC3000M](https://www.nesdev.org/wiki/NES_2.0_Mapper_443) | its page | interrupt, readable registers, reset |
| 444 | 0 | [NC7000M](https://www.nesdev.org/wiki/NES_2.0_Mapper_444) | its page | interrupt, readable registers, reset |
| 444 | 1 | [NC7000M](https://www.nesdev.org/wiki/NES_2.0_Mapper_444) | its page | interrupt, readable registers, reset |
| 444 | 2 | [NC7000M](https://www.nesdev.org/wiki/NES_2.0_Mapper_444) | its page | interrupt, readable registers, reset |
| 444 | 3 | [NC7000M](https://www.nesdev.org/wiki/NES_2.0_Mapper_444) | its page | interrupt, readable registers, reset |
| 445 | 0 | [DG574B](https://www.nesdev.org/wiki/NES_2.0_Mapper_445) | its page | interrupt, reset |
| 446 | 0 | [SMD172B_FPGA](https://www.nesdev.org/wiki/NES_2.0_Mapper_446) | its page | reset |
| 446 | 1 | [SMD172B_FPGA](https://www.nesdev.org/wiki/NES_2.0_Mapper_446) | its page | interrupt, sound, readable registers, reset |
| 446 | 2 | [SMD172B_FPGA](https://www.nesdev.org/wiki/NES_2.0_Mapper_446) | its page | interrupt, sound, readable registers, reset |
| 446 | 3 | [SMD172B_FPGA](https://www.nesdev.org/wiki/NES_2.0_Mapper_446) | its page | interrupt, reset |
| 447 | 0 | [KL-06](https://www.nesdev.org/wiki/NES_2.0_Mapper_447) | its page | interrupt, reset |
| 448 | 0 | [830768C](https://www.nesdev.org/wiki/NES_2.0_Mapper_448) | its page | interrupt, reset |
| 449 | 0 | [Super Games King](https://www.nesdev.org/wiki/NES_2.0_Mapper_449) | its page | readable registers, reset |
| 450 | 0 | [YY841157C](https://www.nesdev.org/wiki/NES_2.0_Mapper_450) | its page | reset |
| 451 | 0 | [Haratyler HG](https://www.nesdev.org/wiki/NES_2.0_Mapper_451) | its page | interrupt |
| 452 | 0 | [DS-9-27](https://www.nesdev.org/wiki/NES_2.0_Mapper_452) | its page | reset |
| 453 | 0 | [Realtec 8042](https://www.nesdev.org/wiki/NES_2.0_Mapper_453) | its page | reset |
| 454 | 0 | [110-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_454) | its page | reset |
| 455 | 0 | [NTDEC N625836](https://www.nesdev.org/wiki/NES_2.0_Mapper_455) | its page | interrupt, reset |
| 456 | 0 | [Realtec K6C3001A](https://www.nesdev.org/wiki/NES_2.0_Mapper_456) | its page | interrupt, reset |
| 457 | 0 | [810431C](https://www.nesdev.org/wiki/NES_2.0_Mapper_457) | its page | interrupt, reset |
| 458 | 0 | [K-3102](https://www.nesdev.org/wiki/NES_2.0_Mapper_458) | its page | interrupt, readable registers, reset |
| 458 | 1 | [GN-23](https://www.nesdev.org/wiki/NES_2.0_Mapper_458) | its page | interrupt, readable registers, reset |
| 459 | 0 | [VQ-168](https://www.nesdev.org/wiki/NES_2.0_Mapper_459) | one emulator | reset |
| 460 | 0 | [FC-29-40](https://www.nesdev.org/wiki/NES_2.0_Mapper_460) | its page | interrupt, readable registers, reset |
| 461 | 0 | [CM-9309](https://www.nesdev.org/wiki/NES_2.0_Mapper_461) | its page | reset |
| 462 | 0 | [971107-00G](https://www.nesdev.org/wiki/NES_2.0_Mapper_462) | one emulator | reset |
| 463 | 0 | [YH810X1](https://www.nesdev.org/wiki/NES_2.0_Mapper_463) | one emulator | reset |
| 467 | 0 | [47-2](https://www.nesdev.org/wiki/NES_2.0_Mapper_467) | its page | interrupt, reset |
| 470 | 0 | [INX_007T_V01](https://www.nesdev.org/wiki/NES_2.0_Mapper_470) | its page | reset |
| 471 | 0 | [Impact Soft IM1](https://www.nesdev.org/wiki/NES_2.0_Mapper_471) | its page | interrupt |
| 472 | 0 | [FK-206 JG](https://www.nesdev.org/wiki/NES_2.0_Mapper_472) | one emulator | interrupt, readable registers, reset |
| 473 | 0 | [KJ01A-18](https://www.nesdev.org/wiki/NES_2.0_Mapper_473) | its page | interrupt, reset |
| 474 | 0 | [NROM-383](https://www.nesdev.org/wiki/NES_2.0_Mapper_474) | its page |  |
| 474 | 1 | [NROM-368](https://www.nesdev.org/wiki/NES_2.0_Mapper_474) | its page |  |
| 476 | 0 | [Croaky Karaoke](https://www.nesdev.org/wiki/NES_2.0_Mapper_476) | one emulator | reset |
| 481 | 0 | [Subor 045N](https://www.nesdev.org/wiki/NES_2.0_Mapper_481) | its page | reset |
| 487 | 0 | [AVE NINA-08](https://www.nesdev.org/wiki/NES_2.0_Mapper_487) | its page | reset |
| 493 | 0 | [Maxivision 30](https://www.nesdev.org/wiki/NES_2.0_Mapper_493) | its page | bus conflicts, reset |
| 495 | 0 | [N-46](https://www.nesdev.org/wiki/NES_2.0_Mapper_495) | its page |  |
| 497 | 0 | [Subor LOGO](https://www.nesdev.org/wiki/NES_2.0_Mapper_497) | its page |  |
| 512 | 0 | [Sachen Zhongguo Daheng](https://www.nesdev.org/wiki/NES_2.0_Mapper_512) | its page | interrupt |
| 513 | 0 | [Sachen 9602B](https://www.nesdev.org/wiki/NES_2.0_Mapper_513) | its page | interrupt |
| 514 | 0 | [Subor Karaoke](https://www.nesdev.org/wiki/NES_2.0_Mapper_514) | its page |  |
| 515 | 0 | [Family Noraebang](https://www.nesdev.org/wiki/NES_2.0_Mapper_515) | its page | readable registers |
| 516 | 0 | [Brilliant Com Cocoma Pack](https://www.nesdev.org/wiki/NES_2.0_Mapper_516) | its page | interrupt |
| 517 | 0 | [Kkachi-wa Nolae Chingu](https://www.nesdev.org/wiki/NES_2.0_Mapper_517) | its page | readable registers |
| 518 | 0 | [Subor SB-97](https://www.nesdev.org/wiki/NES_2.0_Mapper_518) | its page | readable registers |
| 519 | 0 | [EH8813A](https://www.nesdev.org/wiki/NES_2.0_Mapper_519) | its page | readable registers, reset |
| 520 | 0 | [Datach 2-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_520) | its page | interrupt |
| 521 | 0 | [DREAMTECH01](https://www.nesdev.org/wiki/NES_2.0_Mapper_521) | its page |  |
| 522 | 0 | [Whirlwind Manu LH10](https://www.nesdev.org/wiki/NES_2.0_Mapper_522) | its page |  |
| 523 | 0 | [Jncota Fengshenbang](https://www.nesdev.org/wiki/NES_2.0_Mapper_523) | its page | interrupt, reset |
| 524 | 0 | [BTL-900218](https://www.nesdev.org/wiki/NES_2.0_Mapper_524) | its page | interrupt |
| 525 | 0 | [Kaiser KS-7021A](https://www.nesdev.org/wiki/NES_2.0_Mapper_525) | its page |  |
| 526 | 0 | [BJ-56](https://www.nesdev.org/wiki/NES_2.0_Mapper_526) | its page | interrupt |
| 527 | 0 | [AX-40G](https://www.nesdev.org/wiki/NES_2.0_Mapper_527) | its page |  |
| 528 | 0 | [831128C 2-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_528) | its page | interrupt |
| 529 | 0 | [T-230](https://www.nesdev.org/wiki/NES_2.0_Mapper_529) | its page | interrupt, readable registers |
| 530 | 0 | [AX5705](https://www.nesdev.org/wiki/NES_2.0_Mapper_530) | its page | interrupt |
| 531 | 0 | [LittleCom PC-95](https://forums.nesdev.org/viewtopic.php?t=18077) | its page | interrupt, readable registers |
| 532 | 0 | [Namco 163 for a game with painted text](https://forums.nesdev.org/viewtopic.php?t=16465) | its page | interrupt, sound, readable registers |
| 533 | 0 | [Sachen 3014](https://www.nesdev.org/wiki/NES_2.0_Mapper_533) | its page | bus conflicts, readable registers |
| 534 | 0 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 534 | 1 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 534 | 2 | [TEC9719](https://www.nesdev.org/wiki/NES_2.0_Mapper_534) | its page | interrupt, readable registers, reset |
| 535 | 0 | [Whirlwind Manu LH53](https://www.nesdev.org/wiki/NES_2.0_Mapper_535) | its page | interrupt |
| 536 | 0 | [FS303](https://www.nesdev.org/wiki/NES_2.0_Mapper_536) | its page | interrupt |
| 537 | 0 | [FS303](https://www.nesdev.org/wiki/NES_2.0_Mapper_537) | its page | interrupt |
| 538 | 0 | [60-1064-16L](https://www.nesdev.org/wiki/NES_2.0_Mapper_538) | its page |  |
| 539 | 0 | [Hikari Shinwa](https://www.nesdev.org/wiki/NES_2.0_Mapper_539) | its page | readable registers |
| 540 | 0 | [EJ-4003](https://www.nesdev.org/wiki/NES_2.0_Mapper_540) | its page | interrupt, reset |
| 541 | 0 | [LittleCom 160-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_541) | its page |  |
| 542 | 0 | [Mao Zedong's Birthday](https://www.nesdev.org/wiki/NES_2.0_Mapper_542) | its page | interrupt |
| 543 | 0 | [CH-501 5-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_543) | its page |  |
| 544 | 0 | [Waixing FS306](https://www.nesdev.org/wiki/NES_2.0_Mapper_544) | its page | interrupt |
| 545 | 0 | [ST-80 4-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_545) | its page | interrupt, reset |
| 546 | 0 | [10-in-1 with an MMC1 game](https://www.nesdev.org/wiki/NES_2.0_Mapper_546) | one emulator | reset |
| 547 | 0 | [Konami Q-Ta](https://www.nesdev.org/wiki/NES_2.0_Mapper_547) | its page | interrupt, readable registers |
| 548 | 0 | [Co Tung CTC-15](https://www.nesdev.org/wiki/NES_2.0_Mapper_548) | its page | interrupt |
| 549 | 0 | [Kaiser KS-7016B](https://www.nesdev.org/wiki/NES_2.0_Mapper_549) | its program |  |
| 550 | 0 | [JY820845C 7-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_550) | its page | reset |
| 551 | 0 | [Jncota 178](https://www.nesdev.org/wiki/NES_2.0_Mapper_551) | its page |  |
| 552 | 0 | [Taito X1-017](https://www.nesdev.org/wiki/Taito_X1-017) | its page | interrupt, readable registers |
| 553 | 0 | [Sachen 3013](https://www.nesdev.org/wiki/NES_2.0_Mapper_553) | its page | readable registers |
| 554 | 0 | [Kaiser KS-7010](https://www.nesdev.org/wiki/NES_2.0_Mapper_554) | its page | readable registers |
| 555 | 0 | [Nintendo Campus Challenge 1991](https://www.nesdev.org/wiki/NES_2.0_Mapper_555) | its program | interrupt, readable registers, reset |
| 556 | 0 | [JY-215 7-in-1](https://www.nesdev.org/wiki/NES_2.0_Mapper_556) | its page | interrupt, reset |
| 557 | 0 | [NTDEC 2718](https://www.nesdev.org/wiki/NES_2.0_Mapper_557) | its program |  |
| 558 | 0 | [Yancheng YC-03-09](https://www.nesdev.org/wiki/NES_2.0_Mapper_558) | its page | readable registers, reset |
| 559 | 0 | [Subor Sangokushi II](https://www.nesdev.org/wiki/NES_2.0_Mapper_544) | several emulators | interrupt |
| 560 | 0 | [C/E BASIC](https://www.nesdev.org/wiki/NES_2.0_Mapper_560) | its page | reset |
| 560 | 1 | [C/E BASIC](https://www.nesdev.org/wiki/NES_2.0_Mapper_560) | its page | reset |
| 561 | 0 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 1 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 2 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 3 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 4 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 5 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 6 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 561 | 7 | [Super Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_561) | its page | interrupt |
| 562 | 0 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 1 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 2 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 3 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 4 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 5 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 6 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 562 | 7 | [Turbo Game Doctor](https://www.nesdev.org/wiki/NES_2.0_Mapper_562) | its page | interrupt, readable registers |
| 564 | 0 | [NTDEC 22-in-1](https://www.nesdev.org/wiki/Mapper) | one emulator | reset |
| 594 | 0 | [Rinco Talkman](https://www.nesdev.org/wiki/NES_2.0_Mapper_594) | its page | interrupt, readable registers |
| 595 | 0 | [NES-4MROM-512](https://www.nesdev.org/wiki/NES_2.0_Mapper_595) | its page |  |
| 600 | 0 | [UM6578 (ABL)](https://www.nesdev.org/wiki/NES_2.0_Mapper_600) | its page | sound, readable registers, reset |
| 601 | 0 | [UM6578 (dreamGEAR)](https://www.nesdev.org/wiki/NES_2.0_Mapper_601) | its page | sound, readable registers, reset |
| 602 | 0 | [Subor SB-2000](https://www.nesdev.org/wiki/NES_2.0_Mapper_602) | its page | readable registers, reset |
| 682 | 0 | [Rainbow](https://github.com/BrokeStudio/rainbow-net/blob/master/NES/mapper-doc.md) | its page | interrupt, sound, readable registers, reset |
