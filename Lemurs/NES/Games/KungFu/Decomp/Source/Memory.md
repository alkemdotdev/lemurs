# Kung Fu · Look up which instructions use each RAM field

**TL;DR** The US program names 271 working-memory fields in 2,242 instruction operands.

Each address links to assembly. The adjacent C link opens the same instruction.
These are static references. Indexed operands name the base of an array, and
a pointer can select another address. A reference does not establish execution.
Return to the [routine index](Index.md) or [address map](../Map.md).

## `$0010` · `ppuCtrlShadow`

- **Read** [`$82D6`](kungfu.s#L813) [C](kungfu.c#L1331) · [`$838A`](kungfu.s#L907) [C](kungfu.c#L1513) · [`$8D9A`](kungfu.s#L2348) [C](kungfu.c#L4222) · [`$8E18`](kungfu.s#L2418) [C](kungfu.c#L4329) · [`$8EB1`](kungfu.s#L2497) [C](kungfu.c#L4517) · [`$8F68`](kungfu.s#L2614) [C](kungfu.c#L4737) · [`$DAF9`](kungfu.s#L10817) [C](kungfu.c#L18674)
- **Write** [`$82DD`](kungfu.s#L817) [C](kungfu.c#L1335) · [`$8E1F`](kungfu.s#L2423) [C](kungfu.c#L4337) · [`$8EBA`](kungfu.s#L2501) [C](kungfu.c#L4521) · [`$8FB6`](kungfu.s#L2661) [C](kungfu.c#L4818) · [`$DB04`](kungfu.s#L10823) [C](kungfu.c#L18687)

## `$0011` · `ppuMaskShadow`

- **Read** [`$8304`](kungfu.s#L833) [C](kungfu.c#L1363)
- **Write** [`$830B`](kungfu.s#L836) [C](kungfu.c#L1366)

## `$0012` · `scrollX`

- **Read** [`$8734`](kungfu.s#L1441) [C](kungfu.c#L2416) · [`$8E88`](kungfu.s#L2476) [C](kungfu.c#L4492) · [`$A74D`](kungfu.s#L3602) [C](kungfu.c#L5780) · [`$A7A7`](kungfu.s#L3654) [C](kungfu.c#L5887) · [`$A7B7`](kungfu.s#L3662) [C](kungfu.c#L5906) · [`$A7CE`](kungfu.s#L3676) [C](kungfu.c#L5930) · [`$AA45`](kungfu.s#L4063) [C](kungfu.c#L6662) · [`$AA57`](kungfu.s#L4072) [C](kungfu.c#L6686) · [`$AAB2`](kungfu.s#L4127) [C](kungfu.c#L6788) · [`$BAA5`](kungfu.s#L6442) [C](kungfu.c#L10993) · [`$BAC4`](kungfu.s#L6461) [C](kungfu.c#L11033) · [`$BAD2`](kungfu.s#L6471) [C](kungfu.c#L11052) · [`$D60A`](kungfu.s#L10098) [C](kungfu.c#L17337)
- **Write** [`$8966`](kungfu.s#L1745) [C](kungfu.c#L3110) · [`$8FBA`](kungfu.s#L2663) [C](kungfu.c#L4820) · [`$A7D0`](kungfu.s#L3677) [C](kungfu.c#L5931)

## `$0013` · `scrollY`

- **Write** [`$8FBF`](kungfu.s#L2665) [C](kungfu.c#L4822)

## `$0014` · `joypads`

- **Read** [`$836C`](kungfu.s#L891) [C](kungfu.c#L1475) · [`$8471`](kungfu.s#L1038) [C](kungfu.c#L1722) · [`$87B1`](kungfu.s#L1505) [C](kungfu.c#L2561) · [`$892D`](kungfu.s#L1710) [C](kungfu.c#L3050) · [`$9008`](kungfu.s#L2708) [C](kungfu.c#L4890) · [`$9023`](kungfu.s#L2721) [C](kungfu.c#L4907)
- **Write** [`$9010`](kungfu.s#L2712) [C](kungfu.c#L4894)

## `$0018` · `rngState`

- **Read** [`$833B`](kungfu.s#L864) [C](kungfu.c#L1426) · [`$AA91`](kungfu.s#L4105) [C](kungfu.c#L6753) · [`$AB14`](kungfu.s#L4184) [C](kungfu.c#L6892) · [`$AB5D`](kungfu.s#L4224) [C](kungfu.c#L6970) · [`$AC87`](kungfu.s#L4396) [C](kungfu.c#L7290) · [`$AEAB`](kungfu.s#L4727) [C](kungfu.c#L7936) · [`$AEB6`](kungfu.s#L4737) [C](kungfu.c#L7952) · [`$AF6A`](kungfu.s#L4832) [C](kungfu.c#L8131) · [`$B810`](kungfu.s#L6068) [C](kungfu.c#L10322) · [`$B83E`](kungfu.s#L6092) [C](kungfu.c#L10376) · [`$BE7D`](kungfu.s#L6795) [C](kungfu.c#L11397) · [`$D52F`](kungfu.s#L9950) [C](kungfu.c#L17067)
- **Read, modify and write** [`$834B`](kungfu.s#L874) [C](kungfu.c#L1443)
- **Write** [`$84EA`](kungfu.s#L1102) [C](kungfu.c#L1837)

## `$0020` · `timerTick`

- **Read** [`$89A4`](kungfu.s#L1778) [C](kungfu.c#L3178)
- **Read, modify and write** [`$8323`](kungfu.s#L848) [C](kungfu.c#L1385)
- **Write** [`$8329`](kungfu.s#L851) [C](kungfu.c#L1392) · [`$837F`](kungfu.s#L901) [C](kungfu.c#L1497) · [`$84D4`](kungfu.s#L1091) [C](kungfu.c#L1819)

## `$0021` · `timersFast`

- **Read** [`$832D`](kungfu.s#L854) [C](kungfu.c#L1398) · [`$8763`](kungfu.s#L1466) [C](kungfu.c#L2463) · [`$89C6`](kungfu.s#L1799) [C](kungfu.c#L3212) · [`$8BB5`](kungfu.s#L2097) [C](kungfu.c#L3761) · [`$A877`](kungfu.s#L3778) [C](kungfu.c#L6127) · [`$A898`](kungfu.s#L3803) [C](kungfu.c#L6172) · [`$A8A9`](kungfu.s#L3815) [C](kungfu.c#L6198) · [`$D297`](kungfu.s#L9539) [C](kungfu.c#L16342)
- **Read, modify and write** [`$8331`](kungfu.s#L856) [C](kungfu.c#L1404)
- **Write** [`$89CC`](kungfu.s#L1803) [C](kungfu.c#L3220) · [`$8BB2`](kungfu.s#L2094) [C](kungfu.c#L3755) · [`$8BBF`](kungfu.s#L2103) [C](kungfu.c#L3771) · [`$A4FD`](kungfu.s#L3252) [C](kungfu.c#L5080) · [`$A535`](kungfu.s#L3288) [C](kungfu.c#L5152) · [`$A5B9`](kungfu.s#L3370) [C](kungfu.c#L5309) · [`$A891`](kungfu.s#L3796) [C](kungfu.c#L6158) · [`$A89E`](kungfu.s#L3806) [C](kungfu.c#L6179) · [`$A8B5`](kungfu.s#L3823) [C](kungfu.c#L6214) · [`$A8C9`](kungfu.s#L3834) [C](kungfu.c#L6231) · [`$C492`](kungfu.s#L7688) [C](kungfu.c#L13116)

## `$0023` · `actionLockTimer`

- **Read** [`$A486`](kungfu.s#L3187) [C](kungfu.c#L4934) · [`$A82B`](kungfu.s#L3736) [C](kungfu.c#L6051) · [`$A86D`](kungfu.s#L3772) [C](kungfu.c#L6113)
- **Write** [`$A866`](kungfu.s#L3766) [C](kungfu.c#L6101)

## `$0024` · `walkCarryTimer`

- **Read** [`$A503`](kungfu.s#L3256) [C](kungfu.c#L5088)
- **Write** [`$A80F`](kungfu.s#L3717) [C](kungfu.c#L6011)

## `$0025` · `boss4CastTimer`

- **Read** [`$D151`](kungfu.s#L9358) [C](kungfu.c#L15996) · [`$D1C5`](kungfu.s#L9424) [C](kungfu.c#L16135) · [`$DA53`](kungfu.s#L10717) [C](kungfu.c#L18515)
- **Write** [`$D19D`](kungfu.s#L9399) [C](kungfu.c#L16092) · [`$D226`](kungfu.s#L9472) [C](kungfu.c#L16217) · [`$DA2C`](kungfu.s#L10690) [C](kungfu.c#L18462)

## `$002A` · `scrollTimer`

- **Read** [`$A76B`](kungfu.s#L3622) [C](kungfu.c#L5823)
- **Write** [`$A78A`](kungfu.s#L3638) [C](kungfu.c#L5854)

## `$002B` · `objActTimer`

- **Read** [`$AEA1`](kungfu.s#L4720) [C](kungfu.c#L7922) · [`$B108`](kungfu.s#L5069) [C](kungfu.c#L8612) · [`$B199`](kungfu.s#L5156) [C](kungfu.c#L8791) · [`$B1F6`](kungfu.s#L5222) [C](kungfu.c#L8907) · [`$BDF1`](kungfu.s#L6716) [C](kungfu.c#L11231) · [`$BE8A`](kungfu.s#L6804) [C](kungfu.c#L11416) · [`$D24B`](kungfu.s#L9496) [C](kungfu.c#L16265) · [`$D276`](kungfu.s#L9521) [C](kungfu.c#L16307) · [`$D8F0`](kungfu.s#L10507) [C](kungfu.c#L18122) · [`$D968`](kungfu.s#L10579) [C](kungfu.c#L18260)
- **Write** [`$ACA9`](kungfu.s#L4413) [C](kungfu.c#L7314) · [`$B112`](kungfu.s#L5074) [C](kungfu.c#L8625) · [`$B162`](kungfu.s#L5120) [C](kungfu.c#L8728) · [`$B1C3`](kungfu.s#L5182) [C](kungfu.c#L8838) · [`$B1FC`](kungfu.s#L5225) [C](kungfu.c#L8914) · [`$BDFD`](kungfu.s#L6722) [C](kungfu.c#L11241) · [`$BE6C`](kungfu.s#L6785) [C](kungfu.c#L11380) · [`$BEDD`](kungfu.s#L6849) [C](kungfu.c#L11493) · [`$D219`](kungfu.s#L9464) [C](kungfu.c#L16206) · [`$D26C`](kungfu.s#L9516) [C](kungfu.c#L16299) · [`$D90D`](kungfu.s#L10523) [C](kungfu.c#L18153) · [`$D92E`](kungfu.s#L10542) [C](kungfu.c#L18189) · [`$D985`](kungfu.s#L10595) [C](kungfu.c#L18291) · [`$D997`](kungfu.s#L10606) [C](kungfu.c#L18312) · [`$D9B5`](kungfu.s#L10625) [C](kungfu.c#L18352) · [`$DA09`](kungfu.s#L10671) [C](kungfu.c#L18430)

## `$0032` · `bossHitWindow`

- **Read** [`$D046`](kungfu.s#L9214) [C](kungfu.c#L15690) · [`$D138`](kungfu.s#L9343) [C](kungfu.c#L15967)
- **Write** [`$D06C`](kungfu.s#L9232) [C](kungfu.c#L15730) · [`$D148`](kungfu.s#L9353) [C](kungfu.c#L15988)

## `$0033` · `spawnGapTimer`

- **Read** [`$8D11`](kungfu.s#L2274) [C](kungfu.c#L4089) · [`$8D6C`](kungfu.s#L2319) [C](kungfu.c#L4170) · [`$A9BF`](kungfu.s#L3982) [C](kungfu.c#L6505)
- **Write** [`$8D17`](kungfu.s#L2277) [C](kungfu.c#L4096) · [`$8D72`](kungfu.s#L2322) [C](kungfu.c#L4177) · [`$8DD1`](kungfu.s#L2378) [C](kungfu.c#L4269) · [`$AACC`](kungfu.s#L4142) [C](kungfu.c#L6817)

## `$0035` · `timersSlow`

- **Read** [`$83B4`](kungfu.s#L931) [C](kungfu.c#L1565)
- **Write** [`$837C`](kungfu.s#L899) [C](kungfu.c#L1495) · [`$84B8`](kungfu.s#L1078) [C](kungfu.c#L1799) · [`$88BD`](kungfu.s#L1642) [C](kungfu.c#L2906) · [`$8C50`](kungfu.s#L2189) [C](kungfu.c#L3956) · [`$8CCF`](kungfu.s#L2238) [C](kungfu.c#L4027)

## `$0036` · `modeWaitTimer`

- **Read** [`$8466`](kungfu.s#L1031) [C](kungfu.c#L1708) · [`$8859`](kungfu.s#L1582) [C](kungfu.c#L2793) · [`$893B`](kungfu.s#L1718) [C](kungfu.c#L3068)
- **Write** [`$8463`](kungfu.s#L1028) [C](kungfu.c#L1702) · [`$88A4`](kungfu.s#L1623) [C](kungfu.c#L2870) · [`$B262`](kungfu.s#L5299) [C](kungfu.c#L9061)

## `$0037` · `floorStartTimer`

- **Read** [`$874B`](kungfu.s#L1452) [C](kungfu.c#L2442)
- **Write** [`$876D`](kungfu.s#L1472) [C](kungfu.c#L2476)

## `$0038` · `sceneTimer`

- **Read** [`$8992`](kungfu.s#L1768) [C](kungfu.c#L3157) · [`$8AE8`](kungfu.s#L1976) [C](kungfu.c#L3538) · [`$8BF5`](kungfu.s#L2136) [C](kungfu.c#L3834) · [`$8C3C`](kungfu.s#L2178) [C](kungfu.c#L3937) · [`$8C6B`](kungfu.s#L2204) [C](kungfu.c#L3985) · [`$D229`](kungfu.s#L9476) [C](kungfu.c#L16227)
- **Write** [`$8998`](kungfu.s#L1771) [C](kungfu.c#L3164) · [`$8B6F`](kungfu.s#L2051) [C](kungfu.c#L3670) · [`$8BDE`](kungfu.s#L2121) [C](kungfu.c#L3807) · [`$8C23`](kungfu.s#L2163) [C](kungfu.c#L3906) · [`$A70A`](kungfu.s#L3562) [C](kungfu.c#L5695) · [`$D215`](kungfu.s#L9460) [C](kungfu.c#L16199)

## `$003B` · `scrollActiveTimer`

- **Read** [`$AA05`](kungfu.s#L4028) [C](kungfu.c#L6594) · [`$AAC0`](kungfu.s#L4135) [C](kungfu.c#L6803)
- **Write** [`$A72F`](kungfu.s#L3585) [C](kungfu.c#L5741)

## `$003C` · `bossWaitTimer`

- **Read** [`$D1C3`](kungfu.s#L9422) [C](kungfu.c#L16133) · [`$D36F`](kungfu.s#L9667) [C](kungfu.c#L16564)
- **Write** [`$A96B`](kungfu.s#L3937) [C](kungfu.c#L6421) · [`$D23C`](kungfu.s#L9485) [C](kungfu.c#L16240) · [`$D357`](kungfu.s#L9654) [C](kungfu.c#L16531) · [`$D428`](kungfu.s#L9787) [C](kungfu.c#L16767)

## `$003D` · `floor2DropTimer`

- **Read** [`$AB48`](kungfu.s#L4213) [C](kungfu.c#L6940)
- **Write** [`$AC27`](kungfu.s#L4345) [C](kungfu.c#L7187)

## `$003E` · `bossHealTimer`

- **Read** [`$C7C1`](kungfu.s#L8155) [C](kungfu.c#L13939)
- **Write** [`$C7C7`](kungfu.s#L8158) [C](kungfu.c#L13946)

## `$003F` · `objSlowTimer`

- **Read** [`$AF66`](kungfu.s#L4830) [C](kungfu.c#L8125) · [`$AFFE`](kungfu.s#L4923) [C](kungfu.c#L8314) · [`$B069`](kungfu.s#L4983) [C](kungfu.c#L8444) · [`$B106`](kungfu.s#L5068) [C](kungfu.c#L8611) · [`$BF61`](kungfu.s#L6924) [C](kungfu.c#L11633) · [`$BF8A`](kungfu.s#L6948) [C](kungfu.c#L11688) · [`$BFA3`](kungfu.s#L6962) [C](kungfu.c#L11720) · [`$D24F`](kungfu.s#L9498) [C](kungfu.c#L16271)
- **Write** [`$AEBE`](kungfu.s#L4742) [C](kungfu.c#L7964) · [`$AF7A`](kungfu.s#L4840) [C](kungfu.c#L8147) · [`$B064`](kungfu.s#L4980) [C](kungfu.c#L8438) · [`$B13E`](kungfu.s#L5097) [C](kungfu.c#L8682) · [`$B15A`](kungfu.s#L5114) [C](kungfu.c#L8716) · [`$B16A`](kungfu.s#L5124) [C](kungfu.c#L8736) · [`$B2AA`](kungfu.s#L5335) [C](kungfu.c#L9115) · [`$BEE8`](kungfu.s#L6857) [C](kungfu.c#L11504) · [`$BEF8`](kungfu.s#L6863) [C](kungfu.c#L11514) · [`$BF5A`](kungfu.s#L6919) [C](kungfu.c#L11623) · [`$D266`](kungfu.s#L9512) [C](kungfu.c#L16292)

## `$0047` · `floorMarkerTimer`

- **Read** [`$CD07`](kungfu.s#L8898) [C](kungfu.c#L15285)
- **Write** [`$8DDE`](kungfu.s#L2389) [C](kungfu.c#L4286) · [`$CD13`](kungfu.s#L8904) [C](kungfu.c#L15295)

## `$0049` · `frameCounter`

- **Read** [`$881D`](kungfu.s#L1551) [C](kungfu.c#L2702) · [`$8A07`](kungfu.s#L1836) [C](kungfu.c#L3278) · [`$8BFC`](kungfu.s#L2140) [C](kungfu.c#L3846) · [`$AB57`](kungfu.s#L4220) [C](kungfu.c#L6963) · [`$AE7D`](kungfu.s#L4700) [C](kungfu.c#L7896) · [`$AE86`](kungfu.s#L4706) [C](kungfu.c#L7902) · [`$B007`](kungfu.s#L4928) [C](kungfu.c#L8323) · [`$B049`](kungfu.s#L4962) [C](kungfu.c#L8398) · [`$B1D6`](kungfu.s#L5201) [C](kungfu.c#L8872) · [`$B87C`](kungfu.s#L6126) [C](kungfu.c#L10440) · [`$D79E`](kungfu.s#L10321) [C](kungfu.c#L17777)
- **Read, modify and write** [`$8336`](kungfu.s#L860) [C](kungfu.c#L1415)
- **Write** [`$84D6`](kungfu.s#L1092) [C](kungfu.c#L1820)

## `$004A` · `groupWait`

- **Read** [`$A9C3`](kungfu.s#L3984) [C](kungfu.c#L6511)
- **Read, modify and write** [`$A9C7`](kungfu.s#L3986) [C](kungfu.c#L6517)
- **Write** [`$84D8`](kungfu.s#L1093) [C](kungfu.c#L1821) · [`$AAE7`](kungfu.s#L4158) [C](kungfu.c#L6844)

## `$004B` · `sprLenA`

- **Read** [`$8A32`](kungfu.s#L1859) [C](kungfu.c#L3336) · [`$8A46`](kungfu.s#L1871) [C](kungfu.c#L3355) · [`$8AB7`](kungfu.s#L1947) [C](kungfu.c#L3487) · [`$8CEA`](kungfu.s#L2252) [C](kungfu.c#L4050) · [`$8D2F`](kungfu.s#L2288) [C](kungfu.c#L4114) · [`$8D81`](kungfu.s#L2331) [C](kungfu.c#L4193) · [`$B332`](kungfu.s#L5415) [C](kungfu.c#L9258) · [`$B383`](kungfu.s#L5462) [C](kungfu.c#L9347) · [`$B400`](kungfu.s#L5522) [C](kungfu.c#L9425) · [`$B435`](kungfu.s#L5547) [C](kungfu.c#L9457) · [`$B46B`](kungfu.s#L5574) [C](kungfu.c#L9489) · [`$B68F`](kungfu.s#L5880) [C](kungfu.c#L10016) · [`$B759`](kungfu.s#L5961) [C](kungfu.c#L10135) · [`$D4AC`](kungfu.s#L9869) [C](kungfu.c#L16926)
- **Write** [`$8412`](kungfu.s#L985) [C](kungfu.c#L1645) · [`$897C`](kungfu.s#L1758) [C](kungfu.c#L3132) · [`$8A27`](kungfu.s#L1851) [C](kungfu.c#L3325) · [`$8CFD`](kungfu.s#L2262) [C](kungfu.c#L4067) · [`$8D32`](kungfu.s#L2291) [C](kungfu.c#L4120) · [`$B33B`](kungfu.s#L5419) [C](kungfu.c#L9266) · [`$B3CB`](kungfu.s#L5492) [C](kungfu.c#L9377) · [`$B42D`](kungfu.s#L5542) [C](kungfu.c#L9445) · [`$B462`](kungfu.s#L5567) [C](kungfu.c#L9477) · [`$B4B9`](kungfu.s#L5619) [C](kungfu.c#L9569) · [`$B6C8`](kungfu.s#L5911) [C](kungfu.c#L10061) · [`$B784`](kungfu.s#L5985) [C](kungfu.c#L10166) · [`$D4DB`](kungfu.s#L9896) [C](kungfu.c#L16974)

## `$004C` · `sprLenB`

- **Read** [`$8A51`](kungfu.s#L1880) [C](kungfu.c#L3370) · [`$8A65`](kungfu.s#L1892) [C](kungfu.c#L3389) · [`$B51C`](kungfu.s#L5673) [C](kungfu.c#L9665) · [`$B5AD`](kungfu.s#L5747) [C](kungfu.c#L9777) · [`$B5E7`](kungfu.s#L5780) [C](kungfu.c#L9833) · [`$B925`](kungfu.s#L6227) [C](kungfu.c#L10635) · [`$B983`](kungfu.s#L6272) [C](kungfu.c#L10701) · [`$C03B`](kungfu.s#L7048) [C](kungfu.c#L11899) · [`$C1D4`](kungfu.s#L7289) [C](kungfu.c#L12300) · [`$C624`](kungfu.s#L7914) [C](kungfu.c#L13510) · [`$D81E`](kungfu.s#L10392) [C](kungfu.c#L17920) · [`$D8C2`](kungfu.s#L10483) [C](kungfu.c#L18085)
- **Write** [`$8980`](kungfu.s#L1760) [C](kungfu.c#L3134) · [`$8A29`](kungfu.s#L1852) [C](kungfu.c#L3326) · [`$B54A`](kungfu.s#L5693) [C](kungfu.c#L9685) · [`$B5D7`](kungfu.s#L5769) [C](kungfu.c#L9806) · [`$B625`](kungfu.s#L5815) [C](kungfu.c#L9889) · [`$B970`](kungfu.s#L6258) [C](kungfu.c#L10666) · [`$B99E`](kungfu.s#L6285) [C](kungfu.c#L10714) · [`$C058`](kungfu.s#L7061) [C](kungfu.c#L11912) · [`$C1F1`](kungfu.s#L7302) [C](kungfu.c#L12313) · [`$C649`](kungfu.s#L7933) [C](kungfu.c#L13529) · [`$D83A`](kungfu.s#L10405) [C](kungfu.c#L17933) · [`$D8DF`](kungfu.s#L10496) [C](kungfu.c#L18098)

## `$004D` · `sprLenC`

- **Read** [`$8A70`](kungfu.s#L1901) [C](kungfu.c#L3404) · [`$8A84`](kungfu.s#L1913) [C](kungfu.c#L3423) · [`$BA54`](kungfu.s#L6398) [C](kungfu.c#L10922)
- **Write** [`$8A2B`](kungfu.s#L1853) [C](kungfu.c#L3327) · [`$BA84`](kungfu.s#L6419) [C](kungfu.c#L10947)

## `$004E` · `oamIndex`

- **Read** [`$8A2E`](kungfu.s#L1856) [C](kungfu.c#L3333) · [`$8A4D`](kungfu.s#L1877) [C](kungfu.c#L3367) · [`$8A6C`](kungfu.s#L1898) [C](kungfu.c#L3401) · [`$8A8A`](kungfu.s#L1918) [C](kungfu.c#L3434)
- **Write** [`$8A05`](kungfu.s#L1835) [C](kungfu.c#L3277) · [`$8A4A`](kungfu.s#L1874) [C](kungfu.c#L3361) · [`$8A69`](kungfu.s#L1895) [C](kungfu.c#L3395) · [`$8A88`](kungfu.s#L1916) [C](kungfu.c#L3429)

## `$004F` · `modeStep`

- **Read** [`$83C7`](kungfu.s#L941) [C](kungfu.c#L1579)
- **Read, modify and write** [`$83C9`](kungfu.s#L943) [C](kungfu.c#L1581)
- **Write** [`$8720`](kungfu.s#L1430) [C](kungfu.c#L2398) · [`$88C3`](kungfu.s#L1647) [C](kungfu.c#L2914)

## `$0050` · `displayOn`

- **Read** [`$8300`](kungfu.s#L831) [C](kungfu.c#L1357) · [`$8392`](kungfu.s#L912) [C](kungfu.c#L1525)
- **Write** [`$871D`](kungfu.s#L1428) [C](kungfu.c#L2396) · [`$88C1`](kungfu.s#L1646) [C](kungfu.c#L2913)

## `$0051` · `gameMode`

- **Read** [`$8396`](kungfu.s#L915) [C](kungfu.c#L1532) · [`$83A1`](kungfu.s#L921) [C](kungfu.c#L1549) · [`$83B8`](kungfu.s#L933) [C](kungfu.c#L1571) · [`$88D3`](kungfu.s#L1658) [C](kungfu.c#L2935) · [`$BB60`](kungfu.s#L6546) [C](kungfu.c#L11161)
- **Read, modify and write** [`$84BD`](kungfu.s#L1080) [C](kungfu.c#L1801) · [`$8753`](kungfu.s#L1456) [C](kungfu.c#L2450) · [`$A706`](kungfu.s#L3560) [C](kungfu.c#L5693)
- **Write** [`$88A0`](kungfu.s#L1621) [C](kungfu.c#L2868) · [`$88B9`](kungfu.s#L1639) [C](kungfu.c#L2903) · [`$8C56`](kungfu.s#L2192) [C](kungfu.c#L3959) · [`$8CDA`](kungfu.s#L2243) [C](kungfu.c#L4032)

## `$0052` · `ppuJob`

- **Read** [`$82EE`](kungfu.s#L824) [C](kungfu.c#L1342) · [`$A8EB`](kungfu.s#L3860) [C](kungfu.c#L6280)
- **Write** [`$8315`](kungfu.s#L841) [C](kungfu.c#L1374) · [`$83EE`](kungfu.s#L967) [C](kungfu.c#L1627) · [`$8429`](kungfu.s#L1000) [C](kungfu.c#L1664) · [`$8555`](kungfu.s#L1174) [C](kungfu.c#L1974) · [`$8578`](kungfu.s#L1198) [C](kungfu.c#L2026) · [`$86A5`](kungfu.s#L1357) [C](kungfu.c#L2276) · [`$8747`](kungfu.s#L1449) [C](kungfu.c#L2436) · [`$8751`](kungfu.s#L1455) [C](kungfu.c#L2449) · [`$8959`](kungfu.s#L1736) [C](kungfu.c#L3098) · [`$895E`](kungfu.s#L1741) [C](kungfu.c#L3106) · [`$89AC`](kungfu.s#L1782) [C](kungfu.c#L3186) · [`$89F3`](kungfu.s#L1824) [C](kungfu.c#L3257) · [`$8B30`](kungfu.s#L2015) [C](kungfu.c#L3613) · [`$8B3E`](kungfu.s#L2022) [C](kungfu.c#L3624) · [`$8B49`](kungfu.s#L2029) [C](kungfu.c#L3633) · [`$8B7A`](kungfu.s#L2057) [C](kungfu.c#L3680) · [`$8CE1`](kungfu.s#L2247) [C](kungfu.c#L4038) · [`$8DD9`](kungfu.s#L2383) [C](kungfu.c#L4277) · [`$A759`](kungfu.s#L3609) [C](kungfu.c#L5794) · [`$A765`](kungfu.s#L3617) [C](kungfu.c#L5812) · [`$A92E`](kungfu.s#L3899) [C](kungfu.c#L6337) · [`$A972`](kungfu.s#L3941) [C](kungfu.c#L6425) · [`$B274`](kungfu.s#L5307) [C](kungfu.c#L9073) · [`$C4CA`](kungfu.s#L7718) [C](kungfu.c#L13182) · [`$C539`](kungfu.s#L7778) [C](kungfu.c#L13283)

## `$0053` · `gameB`

- **Read** [`$8557`](kungfu.s#L1175) [C](kungfu.c#L1975) · [`$8643`](kungfu.s#L1298) [C](kungfu.c#L2160) · [`$AC20`](kungfu.s#L4340) [C](kungfu.c#L7175) · [`$AC6A`](kungfu.s#L4382) [C](kungfu.c#L7269) · [`$BFE4`](kungfu.s#L6998) [C](kungfu.c#L11802) · [`$C3C2`](kungfu.s#L7576) [C](kungfu.c#L12904) · [`$C924`](kungfu.s#L8342) [C](kungfu.c#L14263) · [`$C975`](kungfu.s#L8384) [C](kungfu.c#L14353) · [`$CAD9`](kungfu.s#L8569) [C](kungfu.c#L14700) · [`$CB6C`](kungfu.s#L8654) [C](kungfu.c#L14841) · [`$CC03`](kungfu.s#L8743) [C](kungfu.c#L14991) · [`$CC20`](kungfu.s#L8761) [C](kungfu.c#L15034) · [`$CC37`](kungfu.s#L8777) [C](kungfu.c#L15063) · [`$CDA2`](kungfu.s#L8980) [C](kungfu.c#L15413) · [`$D3BB`](kungfu.s#L9713) [C](kungfu.c#L16638)
- **Write** [`$8496`](kungfu.s#L1058) [C](kungfu.c#L1762)

## `$0054` · `gameSelect`

- **Read** [`$8459`](kungfu.s#L1024) [C](kungfu.c#L1698) · [`$8489`](kungfu.s#L1051) [C](kungfu.c#L1753) · [`$8492`](kungfu.s#L1056) [C](kungfu.c#L1760) · [`$84AE`](kungfu.s#L1072) [C](kungfu.c#L1786) · [`$88A7`](kungfu.s#L1626) [C](kungfu.c#L2876)
- **Read, modify and write** [`$8487`](kungfu.s#L1050) [C](kungfu.c#L1752)
- **Write** [`$848D`](kungfu.s#L1053) [C](kungfu.c#L1755)

## `$0055` · `currentPlayer`

- **Read** [`$8522`](kungfu.s#L1139) [C](kungfu.c#L1916) · [`$8668`](kungfu.s#L1315) [C](kungfu.c#L2192) · [`$86D9`](kungfu.s#L1389) [C](kungfu.c#L2336) · [`$87AD`](kungfu.s#L1502) [C](kungfu.c#L2558) · [`$886C`](kungfu.s#L1592) [C](kungfu.c#L2814) · [`$8880`](kungfu.s#L1604) [C](kungfu.c#L2840) · [`$8891`](kungfu.s#L1614) [C](kungfu.c#L2861) · [`$8945`](kungfu.s#L1723) [C](kungfu.c#L3081) · [`$8C25`](kungfu.s#L2164) [C](kungfu.c#L3907) · [`$8C42`](kungfu.s#L2182) [C](kungfu.c#L3945) · [`$A4DC`](kungfu.s#L3235) [C](kungfu.c#L5052) · [`$A56C`](kungfu.s#L3326) [C](kungfu.c#L5229) · [`$CC7D`](kungfu.s#L8813) [C](kungfu.c#L15116) · [`$CCED`](kungfu.s#L8883) [C](kungfu.c#L15256)
- **Write** [`$8440`](kungfu.s#L1010) [C](kungfu.c#L1674) · [`$88B5`](kungfu.s#L1634) [C](kungfu.c#L2892) · [`$8949`](kungfu.s#L1725) [C](kungfu.c#L3083)

## `$0056` · `defeatCount`

- **Read** [`$8524`](kungfu.s#L1141) [C](kungfu.c#L1918)
- **Read, modify and write** [`$8C52`](kungfu.s#L2190) [C](kungfu.c#L3957)
- **Write** [`$8432`](kungfu.s#L1004) [C](kungfu.c#L1668)

## `$0058` · `playerFloor`

- **Read** [`$8530`](kungfu.s#L1148) [C](kungfu.c#L1932) · [`$8C46`](kungfu.s#L2184) [C](kungfu.c#L3947)
- **Read, modify and write** [`$8C44`](kungfu.s#L2183) [C](kungfu.c#L3946)
- **Write** [`$8436`](kungfu.s#L1006) [C](kungfu.c#L1670) · [`$8C4E`](kungfu.s#L2188) [C](kungfu.c#L3955)

## `$005A` · `floorEvent`

- **Pointer** [`$A93B`](kungfu.s#L3909) [C](kungfu.c#L6357)
- **Read** [`$BA3A`](kungfu.s#L6382) [C](kungfu.c#L10892)
- **Write** [`$8613`](kungfu.s#L1276) [C](kungfu.c#L2131)

## `$005C` · `lives`

- **Read** [`$88B1`](kungfu.s#L1632) [C](kungfu.c#L2886) · [`$88D9`](kungfu.s#L1661) [C](kungfu.c#L2942) · [`$8927`](kungfu.s#L1707) [C](kungfu.c#L3043) · [`$893F`](kungfu.s#L1720) [C](kungfu.c#L3074) · [`$CC7F`](kungfu.s#L8814) [C](kungfu.c#L15117)
- **Read, modify and write** [`$8882`](kungfu.s#L1605) [C](kungfu.c#L2841) · [`$CCFF`](kungfu.s#L8891) [C](kungfu.c#L15272)
- **Write** [`$8445`](kungfu.s#L1012) [C](kungfu.c#L1676) · [`$84AC`](kungfu.s#L1071) [C](kungfu.c#L1785)

## `$005E` · `curDefeatCount`

- **Read** [`$8637`](kungfu.s#L1293) [C](kungfu.c#L2155) · [`$8D01`](kungfu.s#L2265) [C](kungfu.c#L4073) · [`$A979`](kungfu.s#L3945) [C](kungfu.c#L6432) · [`$A9F0`](kungfu.s#L4012) [C](kungfu.c#L6561) · [`$AC8C`](kungfu.s#L4399) [C](kungfu.c#L7293)
- **Write** [`$8526`](kungfu.s#L1142) [C](kungfu.c#L1919)

## `$005F` · `floor`

- **Read** [`$853F`](kungfu.s#L1156) [C](kungfu.c#L1947) · [`$856F`](kungfu.s#L1191) [C](kungfu.c#L2008) · [`$858B`](kungfu.s#L1208) [C](kungfu.c#L2043) · [`$85F2`](kungfu.s#L1255) [C](kungfu.c#L2094) · [`$86B3`](kungfu.s#L1368) [C](kungfu.c#L2297) · [`$86E0`](kungfu.s#L1393) [C](kungfu.c#L2340) · [`$86F7`](kungfu.s#L1405) [C](kungfu.c#L2359) · [`$8702`](kungfu.s#L1413) [C](kungfu.c#L2367) · [`$8791`](kungfu.s#L1489) [C](kungfu.c#L2524) · [`$87E9`](kungfu.s#L1531) [C](kungfu.c#L2627) · [`$891B`](kungfu.s#L1701) [C](kungfu.c#L3026) · [`$8B32`](kungfu.s#L2016) [C](kungfu.c#L3614) · [`$8B71`](kungfu.s#L2052) [C](kungfu.c#L3671) · [`$A67F`](kungfu.s#L3478) [C](kungfu.c#L5527) · [`$A73A`](kungfu.s#L3593) [C](kungfu.c#L5755) · [`$A96D`](kungfu.s#L3938) [C](kungfu.c#L6422) · [`$A97D`](kungfu.s#L3947) [C](kungfu.c#L6438) · [`$A9B1`](kungfu.s#L3976) [C](kungfu.c#L6499) · [`$A9F4`](kungfu.s#L4014) [C](kungfu.c#L6567) · [`$AAD2`](kungfu.s#L4145) [C](kungfu.c#L6824) · [`$AAEB`](kungfu.s#L4161) [C](kungfu.c#L6850) · [`$AB0B`](kungfu.s#L4178) [C](kungfu.c#L6882) · [`$AD2E`](kungfu.s#L4500) [C](kungfu.c#L7509) · [`$ADE5`](kungfu.s#L4608) [C](kungfu.c#L7735) · [`$BDD2`](kungfu.s#L6695) [C](kungfu.c#L11187) · [`$BE04`](kungfu.s#L6726) [C](kungfu.c#L11248) · [`$BF96`](kungfu.s#L6955) [C](kungfu.c#L11706) · [`$C143`](kungfu.s#L7208) [C](kungfu.c#L12160) · [`$C187`](kungfu.s#L7244) [C](kungfu.c#L12210) · [`$C3EF`](kungfu.s#L7599) [C](kungfu.c#L12938) · [`$C4EB`](kungfu.s#L7735) [C](kungfu.c#L13219) · [`$C9C0`](kungfu.s#L8422) [C](kungfu.c#L14427) · [`$CD05`](kungfu.s#L8896) [C](kungfu.c#L15283) · [`$D023`](kungfu.s#L9190) [C](kungfu.c#L15640) · [`$D505`](kungfu.s#L9928) [C](kungfu.c#L17034) · [`$D51F`](kungfu.s#L9943) [C](kungfu.c#L17060) · [`$D53C`](kungfu.s#L9959) [C](kungfu.c#L17087) · [`$D5C3`](kungfu.s#L10052) [C](kungfu.c#L17260) · [`$D5CE`](kungfu.s#L10060) [C](kungfu.c#L17278)
- **Write** [`$8532`](kungfu.s#L1149) [C](kungfu.c#L1933)

## `$0060` · `floorClearStep`

- **Read** [`$8AD6`](kungfu.s#L1965) [C](kungfu.c#L3525)
- **Read, modify and write** [`$8B80`](kungfu.s#L2061) [C](kungfu.c#L3687)
- **Write** [`$8B3A`](kungfu.s#L2020) [C](kungfu.c#L3622)

## `$0061` · `scrollNametable`

- **Read** [`$8E92`](kungfu.s#L2480) [C](kungfu.c#L4496) · [`$BACB`](kungfu.s#L6467) [C](kungfu.c#L11046) · [`$BAD9`](kungfu.s#L6477) [C](kungfu.c#L11065)
- **Write** [`$8962`](kungfu.s#L1743) [C](kungfu.c#L3108) · [`$8B5C`](kungfu.s#L2041) [C](kungfu.c#L3652) · [`$A738`](kungfu.s#L3592) [C](kungfu.c#L5754)

## `$0062` · `playerEdgeXHi`

- **Read** [`$8EA8`](kungfu.s#L2491) [C](kungfu.c#L4509)
- **Read, modify and write** [`$A7FA`](kungfu.s#L3703) [C](kungfu.c#L5987) · [`$A803`](kungfu.s#L3709) [C](kungfu.c#L6000)
- **Write** [`$85BA`](kungfu.s#L1232) [C](kungfu.c#L2071) · [`$A8F7`](kungfu.s#L3867) [C](kungfu.c#L6295) · [`$B26B`](kungfu.s#L5303) [C](kungfu.c#L9065)

## `$0063` · `ppuCtrlExtra`

- **Read** [`$8E96`](kungfu.s#L2482) [C](kungfu.c#L4498) · [`$A753`](kungfu.s#L3606) [C](kungfu.c#L5787) · [`$A75F`](kungfu.s#L3614) [C](kungfu.c#L5805) · [`$C53B`](kungfu.s#L7779) [C](kungfu.c#L13284)
- **Write** [`$83DD`](kungfu.s#L956) [C](kungfu.c#L1603) · [`$8AF0`](kungfu.s#L1981) [C](kungfu.c#L3547) · [`$8B76`](kungfu.s#L2055) [C](kungfu.c#L3678) · [`$A769`](kungfu.s#L3620) [C](kungfu.c#L5818)

## `$0064` · `playerEdgeX`

- **Read** [`$8B65`](kungfu.s#L2046) [C](kungfu.c#L3661) · [`$8E9E`](kungfu.s#L2487) [C](kungfu.c#L4505) · [`$A797`](kungfu.s#L3646) [C](kungfu.c#L5867) · [`$A7EC`](kungfu.s#L3695) [C](kungfu.c#L5969) · [`$A7FD`](kungfu.s#L3706) [C](kungfu.c#L5993)
- **Write** [`$85D3`](kungfu.s#L1243) [C](kungfu.c#L2082) · [`$A7FF`](kungfu.s#L3707) [C](kungfu.c#L5994) · [`$A8F5`](kungfu.s#L3866) [C](kungfu.c#L6294) · [`$B269`](kungfu.s#L5302) [C](kungfu.c#L9064)

## `$0065` · `scrollPage`

- **Read** [`$8B58`](kungfu.s#L2039) [C](kungfu.c#L3650) · [`$A734`](kungfu.s#L3590) [C](kungfu.c#L5752) · [`$A745`](kungfu.s#L3598) [C](kungfu.c#L5768) · [`$A7A3`](kungfu.s#L3652) [C](kungfu.c#L5881) · [`$A7B3`](kungfu.s#L3660) [C](kungfu.c#L5900) · [`$A7DD`](kungfu.s#L3686) [C](kungfu.c#L5953) · [`$AA3C`](kungfu.s#L4059) [C](kungfu.c#L6650) · [`$AA4E`](kungfu.s#L4068) [C](kungfu.c#L6674) · [`$AAA7`](kungfu.s#L4120) [C](kungfu.c#L6774) · [`$AAF1`](kungfu.s#L4164) [C](kungfu.c#L6857) · [`$AB3F`](kungfu.s#L4207) [C](kungfu.c#L6927) · [`$BABF`](kungfu.s#L6458) [C](kungfu.c#L11030) · [`$BAD0`](kungfu.s#L6470) [C](kungfu.c#L11051) · [`$D603`](kungfu.s#L10094) [C](kungfu.c#L17333)
- **Read, modify and write** [`$A7CB`](kungfu.s#L3673) [C](kungfu.c#L5924) · [`$A7D4`](kungfu.s#L3679) [C](kungfu.c#L5937)
- **Write** [`$85A2`](kungfu.s#L1219) [C](kungfu.c#L2054)

## `$0066` · `scrollMoved`

- **Read** [`$A7C2`](kungfu.s#L3669) [C](kungfu.c#L5916) · [`$C08E`](kungfu.s#L7093) [C](kungfu.c#L11972) · [`$D7E6`](kungfu.s#L10361) [C](kungfu.c#L17853)
- **Write** [`$8317`](kungfu.s#L842) [C](kungfu.c#L1375) · [`$A7C4`](kungfu.s#L3670) [C](kungfu.c#L5917)

## `$0067` · `playerWalk`

- **Read** [`$A4FF`](kungfu.s#L3253) [C](kungfu.c#L5081) · [`$A696`](kungfu.s#L3492) [C](kungfu.c#L5554) · [`$A6B0`](kungfu.s#L3509) [C](kungfu.c#L5588) · [`$A6E3`](kungfu.s#L3539) [C](kungfu.c#L5653) · [`$A811`](kungfu.s#L3718) [C](kungfu.c#L6012) · [`$A894`](kungfu.s#L3800) [C](kungfu.c#L6165) · [`$AB9B`](kungfu.s#L4265) [C](kungfu.c#L7045) · [`$D28B`](kungfu.s#L9531) [C](kungfu.c#L16324) · [`$D293`](kungfu.s#L9537) [C](kungfu.c#L16336)
- **Write** [`$8AEE`](kungfu.s#L1980) [C](kungfu.c#L3546) · [`$A4CA`](kungfu.s#L3222) [C](kungfu.c#L5023) · [`$A509`](kungfu.s#L3259) [C](kungfu.c#L5095) · [`$A702`](kungfu.s#L3558) [C](kungfu.c#L5691) · [`$A850`](kungfu.s#L3755) [C](kungfu.c#L6079) · [`$A8D9`](kungfu.s#L3843) [C](kungfu.c#L6247) · [`$AE21`](kungfu.s#L4646) [C](kungfu.c#L7810) · [`$C00E`](kungfu.s#L7019) [C](kungfu.c#L11841) · [`$C289`](kungfu.s#L7393) [C](kungfu.c#L12523) · [`$C3E6`](kungfu.s#L7595) [C](kungfu.c#L12934) · [`$C76D`](kungfu.s#L8105) [C](kungfu.c#L13852) · [`$C920`](kungfu.s#L8340) [C](kungfu.c#L14261) · [`$C9AF`](kungfu.s#L8411) [C](kungfu.c#L14402) · [`$CB04`](kungfu.s#L8591) [C](kungfu.c#L14736) · [`$CB95`](kungfu.s#L8675) [C](kungfu.c#L14880) · [`$CDC9`](kungfu.s#L9000) [C](kungfu.c#L15444) · [`$D21D`](kungfu.s#L9466) [C](kungfu.c#L16208)

## `$0068` · `playerPose`

- **Read** [`$87C0`](kungfu.s#L1512) [C](kungfu.c#L2571) · [`$87C9`](kungfu.s#L1516) [C](kungfu.c#L2579) · [`$89CE`](kungfu.s#L1804) [C](kungfu.c#L3221) · [`$8AFA`](kungfu.s#L1986) [C](kungfu.c#L3560) · [`$8B09`](kungfu.s#L1994) [C](kungfu.c#L3575) · [`$8B0E`](kungfu.s#L1996) [C](kungfu.c#L3577) · [`$A4CD`](kungfu.s#L3226) [C](kungfu.c#L5033) · [`$A54B`](kungfu.s#L3305) [C](kungfu.c#L5186) · [`$A87B`](kungfu.s#L3780) [C](kungfu.c#L6133) · [`$A8B9`](kungfu.s#L3825) [C](kungfu.c#L6216) · [`$A8C4`](kungfu.s#L3831) [C](kungfu.c#L6228) · [`$A928`](kungfu.s#L3895) [C](kungfu.c#L6333) · [`$C0D7`](kungfu.s#L7141) [C](kungfu.c#L12040) · [`$C212`](kungfu.s#L7329) [C](kungfu.c#L12371) · [`$C485`](kungfu.s#L7682) [C](kungfu.c#L13106) · [`$D479`](kungfu.s#L9838) [C](kungfu.c#L16862)
- **Read, modify and write** [`$A880`](kungfu.s#L3782) [C](kungfu.c#L6135) · [`$A8A0`](kungfu.s#L3807) [C](kungfu.c#L6180) · [`$A8B7`](kungfu.s#L3824) [C](kungfu.c#L6215) · [`$A8D0`](kungfu.s#L3837) [C](kungfu.c#L6234)
- **Write** [`$89D2`](kungfu.s#L1806) [C](kungfu.c#L3223) · [`$8B04`](kungfu.s#L1991) [C](kungfu.c#L3569) · [`$8C73`](kungfu.s#L2209) [C](kungfu.c#L3994) · [`$A515`](kungfu.s#L3267) [C](kungfu.c#L5109) · [`$A537`](kungfu.s#L3289) [C](kungfu.c#L5153) · [`$A86A`](kungfu.s#L3768) [C](kungfu.c#L6103) · [`$A88F`](kungfu.s#L3794) [C](kungfu.c#L6153) · [`$A8A6`](kungfu.s#L3810) [C](kungfu.c#L6187) · [`$A8E8`](kungfu.s#L3855) [C](kungfu.c#L6269) · [`$C48E`](kungfu.s#L7686) [C](kungfu.c#L13114)

## `$0069` · `playerAction`

- **Read** [`$87BB`](kungfu.s#L1510) [C](kungfu.c#L2569) · [`$87C5`](kungfu.s#L1514) [C](kungfu.c#L2573) · [`$8AF5`](kungfu.s#L1983) [C](kungfu.c#L3553) · [`$A482`](kungfu.s#L3184) [C](kungfu.c#L4931) · [`$A492`](kungfu.s#L3192) [C](kungfu.c#L4947) · [`$A4B3`](kungfu.s#L3209) [C](kungfu.c#L4999) · [`$A50B`](kungfu.s#L3261) [C](kungfu.c#L5100) · [`$A519`](kungfu.s#L3272) [C](kungfu.c#L5117) · [`$A53B`](kungfu.s#L3292) [C](kungfu.c#L5159) · [`$A540`](kungfu.s#L3295) [C](kungfu.c#L5162) · [`$A55C`](kungfu.s#L3314) [C](kungfu.c#L5207) · [`$A5A0`](kungfu.s#L3355) [C](kungfu.c#L5280) · [`$A5AA`](kungfu.s#L3360) [C](kungfu.c#L5289) · [`$A68D`](kungfu.s#L3485) [C](kungfu.c#L5541) · [`$A834`](kungfu.s#L3741) [C](kungfu.c#L6063) · [`$A852`](kungfu.s#L3756) [C](kungfu.c#L6080) · [`$A871`](kungfu.s#L3775) [C](kungfu.c#L6120) · [`$A886`](kungfu.s#L3788) [C](kungfu.c#L6147) · [`$A8AD`](kungfu.s#L3818) [C](kungfu.c#L6205) · [`$A8DC`](kungfu.s#L3848) [C](kungfu.c#L6258) · [`$A905`](kungfu.s#L3875) [C](kungfu.c#L6313) · [`$A917`](kungfu.s#L3885) [C](kungfu.c#L6323) · [`$A925`](kungfu.s#L3893) [C](kungfu.c#L6331) · [`$AA13`](kungfu.s#L4037) [C](kungfu.c#L6610) · [`$ABA4`](kungfu.s#L4269) [C](kungfu.c#L7053) · [`$ABBF`](kungfu.s#L4285) [C](kungfu.c#L7078) · [`$C0C2`](kungfu.s#L7129) [C](kungfu.c#L12021) · [`$C0E3`](kungfu.s#L7147) [C](kungfu.c#L12046) · [`$C208`](kungfu.s#L7323) [C](kungfu.c#L12357) · [`$C376`](kungfu.s#L7529) [C](kungfu.c#L12805) · [`$C47F`](kungfu.s#L7679) [C](kungfu.c#L13099) · [`$C507`](kungfu.s#L7750) [C](kungfu.c#L13241) · [`$C661`](kungfu.s#L7949) [C](kungfu.c#L13562) · [`$C669`](kungfu.s#L7954) [C](kungfu.c#L13574) · [`$C671`](kungfu.s#L7959) [C](kungfu.c#L13586) · [`$C68A`](kungfu.s#L7971) [C](kungfu.c#L13605) · [`$C6A7`](kungfu.s#L7989) [C](kungfu.c#L13633) · [`$C6C5`](kungfu.s#L8007) [C](kungfu.c#L13664) · [`$C6E2`](kungfu.s#L8025) [C](kungfu.c#L13692) · [`$C9DD`](kungfu.s#L8437) [C](kungfu.c#L14461) · [`$CAAA`](kungfu.s#L8544) [C](kungfu.c#L14654) · [`$CAB5`](kungfu.s#L8549) [C](kungfu.c#L14663) · [`$D1D0`](kungfu.s#L9429) [C](kungfu.c#L16148) · [`$D391`](kungfu.s#L9690) [C](kungfu.c#L16600) · [`$D399`](kungfu.s#L9694) [C](kungfu.c#L16608) · [`$D3CC`](kungfu.s#L9726) [C](kungfu.c#L16661) · [`$D3D2`](kungfu.s#L9729) [C](kungfu.c#L16668) · [`$D47D`](kungfu.s#L9840) [C](kungfu.c#L16868)
- **Write** [`$85B3`](kungfu.s#L1228) [C](kungfu.c#L2067) · [`$8C6F`](kungfu.s#L2207) [C](kungfu.c#L3992) · [`$A511`](kungfu.s#L3264) [C](kungfu.c#L5103) · [`$A52A`](kungfu.s#L3283) [C](kungfu.c#L5139) · [`$A53D`](kungfu.s#L3293) [C](kungfu.c#L5160) · [`$A5A2`](kungfu.s#L3356) [C](kungfu.c#L5281) · [`$A693`](kungfu.s#L3488) [C](kungfu.c#L5544) · [`$A862`](kungfu.s#L3764) [C](kungfu.c#L6099) · [`$A888`](kungfu.s#L3790) [C](kungfu.c#L6149) · [`$A8E0`](kungfu.s#L3851) [C](kungfu.c#L6261)

## `$006A` · `playerInput`

- **Read** [`$A4C0`](kungfu.s#L3215) [C](kungfu.c#L5009) · [`$A4DE`](kungfu.s#L3236) [C](kungfu.c#L5053) · [`$A4E9`](kungfu.s#L3243) [C](kungfu.c#L5063) · [`$A52C`](kungfu.s#L3284) [C](kungfu.c#L5140) · [`$A554`](kungfu.s#L3309) [C](kungfu.c#L5202) · [`$A56E`](kungfu.s#L3327) [C](kungfu.c#L5230) · [`$A5D5`](kungfu.s#L3384) [C](kungfu.c#L5335) · [`$A657`](kungfu.s#L3454) [C](kungfu.c#L5473)
- **Write** [`$8728`](kungfu.s#L1436) [C](kungfu.c#L2407) · [`$8775`](kungfu.s#L1475) [C](kungfu.c#L2479) · [`$87B3`](kungfu.s#L1506) [C](kungfu.c#L2562) · [`$8DFC`](kungfu.s#L2404) [C](kungfu.c#L4310)

## `$006B` · `hardRules`

- **Read** [`$8706`](kungfu.s#L1415) [C](kungfu.c#L2373) · [`$A77A`](kungfu.s#L3629) [C](kungfu.c#L5838) · [`$AAE0`](kungfu.s#L4153) [C](kungfu.c#L6832)
- **Write** [`$8560`](kungfu.s#L1180) [C](kungfu.c#L1987)

## `$006C` · `timerMode`

- **Read** [`$C4E5`](kungfu.s#L7732) [C](kungfu.c#L13212) · [`$C6FE`](kungfu.s#L8046) [C](kungfu.c#L13732) · [`$C72F`](kungfu.s#L8073) [C](kungfu.c#L13788) · [`$C765`](kungfu.s#L8101) [C](kungfu.c#L13844) · [`$C839`](kungfu.s#L8216) [C](kungfu.c#L14039)
- **Write** [`$8757`](kungfu.s#L1459) [C](kungfu.c#L2453) · [`$C52A`](kungfu.s#L7772) [C](kungfu.c#L13277) · [`$CC9F`](kungfu.s#L8838) [C](kungfu.c#L15161) · [`$CCC9`](kungfu.s#L8864) [C](kungfu.c#L15207)

## `$006D` · `titleClearUnused`

- **Write** [`$8430`](kungfu.s#L1003) [C](kungfu.c#L1667)

## `$006E` · `lastStep`

- **Read** [`$C9FE`](kungfu.s#L8455) [C](kungfu.c#L14492)
- **Write** [`$B214`](kungfu.s#L5244) [C](kungfu.c#L8949)

## `$006F` · `scriptInitDone`

- **Read** [`$83D9`](kungfu.s#L954) [C](kungfu.c#L1597)
- **Write** [`$83E1`](kungfu.s#L958) [C](kungfu.c#L1605) · [`$88CB`](kungfu.s#L1650) [C](kungfu.c#L2917)

## `$0070` · `hudToggle`

- **Read** [`$8848`](kungfu.s#L1572) [C](kungfu.c#L2769) · [`$8E61`](kungfu.s#L2455) [C](kungfu.c#L4435)
- **Write** [`$8E65`](kungfu.s#L2457) [C](kungfu.c#L4437)

## `$0071` · `floorBanner`

- **Read** [`$8E3D`](kungfu.s#L2439) [C](kungfu.c#L4380)
- **Write** [`$869B`](kungfu.s#L1349) [C](kungfu.c#L2258) · [`$875F`](kungfu.s#L1463) [C](kungfu.c#L2457)

## `$0072` · `lastWalk`

- **Read** [`$A507`](kungfu.s#L3258) [C](kungfu.c#L5094)
- **Write** [`$A813`](kungfu.s#L3719) [C](kungfu.c#L6013)

## `$0073` · `spawnStepFine`

- **Read** [`$A719`](kungfu.s#L3572) [C](kungfu.c#L5715)
- **Write** [`$A732`](kungfu.s#L3588) [C](kungfu.c#L5747)

## `$0074` · `spawnStep`

- **Read** [`$A9BD`](kungfu.s#L3981) [C](kungfu.c#L6504) · [`$AA79`](kungfu.s#L4091) [C](kungfu.c#L6724)
- **Read, modify and write** [`$A71F`](kungfu.s#L3575) [C](kungfu.c#L5722) · [`$A72A`](kungfu.s#L3581) [C](kungfu.c#L5734)
- **Write** [`$85D8`](kungfu.s#L1245) [C](kungfu.c#L2084)

## `$0075` · `spawnLeft`

- **Read** [`$A9CA`](kungfu.s#L3989) [C](kungfu.c#L6523) · [`$A9FE`](kungfu.s#L4023) [C](kungfu.c#L6589)
- **Read, modify and write** [`$AACE`](kungfu.s#L4143) [C](kungfu.c#L6818)
- **Write** [`$A9FB`](kungfu.s#L4019) [C](kungfu.c#L6579)

## `$0076` · `spawnDelaySet`

- **Read** [`$AAC4`](kungfu.s#L4137) [C](kungfu.c#L6809)
- **Write** [`$A9E4`](kungfu.s#L4004) [C](kungfu.c#L6553)

## `$0077` · `spawnSides`

- **Read** [`$AA03`](kungfu.s#L4027) [C](kungfu.c#L6593)
- **Write** [`$A9EC`](kungfu.s#L4010) [C](kungfu.c#L6559)

## `$0078` · `floor2ObjCount`

- **Read** [`$AB51`](kungfu.s#L4217) [C](kungfu.c#L6956)
- **Read, modify and write** [`$AB65`](kungfu.s#L4230) [C](kungfu.c#L6979)

## `$0079` · `floorMarkerBlink`

- **Read** [`$CD0B`](kungfu.s#L8900) [C](kungfu.c#L15291) · [`$CD19`](kungfu.s#L8908) [C](kungfu.c#L15301) · [`$CD48`](kungfu.s#L8933) [C](kungfu.c#L15329)
- **Write** [`$8DE0`](kungfu.s#L2390) [C](kungfu.c#L4287) · [`$CD0F`](kungfu.s#L8902) [C](kungfu.c#L15293) · [`$CD1D`](kungfu.s#L8910) [C](kungfu.c#L15303)

## `$007A` · `bossStep`

- **Read** [`$C8B2`](kungfu.s#L8287) [C](kungfu.c#L14170) · [`$CD6B`](kungfu.s#L8954) [C](kungfu.c#L15367) · [`$CFAA`](kungfu.s#L9113) [C](kungfu.c#L15469) · [`$D007`](kungfu.s#L9171) [C](kungfu.c#L15604) · [`$D020`](kungfu.s#L9187) [C](kungfu.c#L15634) · [`$D34E`](kungfu.s#L9649) [C](kungfu.c#L16526) · [`$D41E`](kungfu.s#L9779) [C](kungfu.c#L16756) · [`$D63E`](kungfu.s#L10128) [C](kungfu.c#L17397) · [`$DA51`](kungfu.s#L10715) [C](kungfu.c#L18513) · [`$DA5C`](kungfu.s#L10721) [C](kungfu.c#L18523) · [`$DAAF`](kungfu.s#L10768) [C](kungfu.c#L18604)
- **Read, modify and write** [`$CFE3`](kungfu.s#L9146) [C](kungfu.c#L15555) · [`$D3FD`](kungfu.s#L9760) [C](kungfu.c#L16719) · [`$DA5A`](kungfu.s#L10720) [C](kungfu.c#L18522)
- **Write** [`$C4B6`](kungfu.s#L7708) [C](kungfu.c#L13164) · [`$CFE7`](kungfu.s#L9148) [C](kungfu.c#L15561) · [`$CFF6`](kungfu.s#L9158) [C](kungfu.c#L15581) · [`$D0C3`](kungfu.s#L9276) [C](kungfu.c#L15825) · [`$D1A6`](kungfu.s#L9403) [C](kungfu.c#L16100) · [`$D30B`](kungfu.s#L9610) [C](kungfu.c#L16465) · [`$D352`](kungfu.s#L9651) [C](kungfu.c#L16528) · [`$D3CA`](kungfu.s#L9725) [C](kungfu.c#L16660) · [`$D3E0`](kungfu.s#L9736) [C](kungfu.c#L16679) · [`$D401`](kungfu.s#L9762) [C](kungfu.c#L16725) · [`$D417`](kungfu.s#L9775) [C](kungfu.c#L16749) · [`$D469`](kungfu.s#L9824) [C](kungfu.c#L16835) · [`$D472`](kungfu.s#L9830) [C](kungfu.c#L16844) · [`$D5C1`](kungfu.s#L10051) [C](kungfu.c#L17259)

## `$007B` · `bossPhase`

- **Read** [`$C147`](kungfu.s#L7210) [C](kungfu.c#L12166) · [`$C18F`](kungfu.s#L7248) [C](kungfu.c#L12222) · [`$C197`](kungfu.s#L7253) [C](kungfu.c#L12234) · [`$C263`](kungfu.s#L7372) [C](kungfu.c#L12472) · [`$C8AC`](kungfu.s#L8284) [C](kungfu.c#L14163) · [`$C8BF`](kungfu.s#L8293) [C](kungfu.c#L14184) · [`$CD61`](kungfu.s#L8949) [C](kungfu.c#L15354) · [`$CD71`](kungfu.s#L8957) [C](kungfu.c#L15374) · [`$CFCC`](kungfu.s#L9132) [C](kungfu.c#L15516) · [`$D073`](kungfu.s#L9236) [C](kungfu.c#L15737) · [`$D0F7`](kungfu.s#L9307) [C](kungfu.c#L15889) · [`$D158`](kungfu.s#L9361) [C](kungfu.c#L16007) · [`$D164`](kungfu.s#L9367) [C](kungfu.c#L16023) · [`$D316`](kungfu.s#L9616) [C](kungfu.c#L16474) · [`$D363`](kungfu.s#L9661) [C](kungfu.c#L16544) · [`$D3A9`](kungfu.s#L9703) [C](kungfu.c#L16628) · [`$DA7E`](kungfu.s#L10737) [C](kungfu.c#L18555) · [`$DAA7`](kungfu.s#L10761) [C](kungfu.c#L18597)
- **Read, modify and write** [`$D59B`](kungfu.s#L10022) [C](kungfu.c#L17217)
- **Write** [`$C4B8`](kungfu.s#L7709) [C](kungfu.c#L13165) · [`$CFF2`](kungfu.s#L9155) [C](kungfu.c#L15575) · [`$D0BE`](kungfu.s#L9273) [C](kungfu.c#L15822) · [`$D0E1`](kungfu.s#L9295) [C](kungfu.c#L15866) · [`$D109`](kungfu.s#L9316) [C](kungfu.c#L15916) · [`$D1A2`](kungfu.s#L9401) [C](kungfu.c#L16098) · [`$D1BB`](kungfu.s#L9416) [C](kungfu.c#L16122) · [`$D305`](kungfu.s#L9607) [C](kungfu.c#L16462) · [`$D355`](kungfu.s#L9653) [C](kungfu.c#L16530) · [`$D3DC`](kungfu.s#L9734) [C](kungfu.c#L16677) · [`$D3EC`](kungfu.s#L9747) [C](kungfu.c#L16696) · [`$D412`](kungfu.s#L9772) [C](kungfu.c#L16746) · [`$D5BE`](kungfu.s#L10049) [C](kungfu.c#L17257) · [`$DA28`](kungfu.s#L10688) [C](kungfu.c#L18460) · [`$DA37`](kungfu.s#L10698) [C](kungfu.c#L18480) · [`$DA4E`](kungfu.s#L10712) [C](kungfu.c#L18507)

## `$007C` · `bossAttacksLeft`

- **Read, modify and write** [`$CFEB`](kungfu.s#L9150) [C](kungfu.c#L15563) · [`$D0B2`](kungfu.s#L9266) [C](kungfu.c#L15808) · [`$D179`](kungfu.s#L9378) [C](kungfu.c#L16053) · [`$D405`](kungfu.s#L9764) [C](kungfu.c#L16727)
- **Write** [`$D544`](kungfu.s#L9965) [C](kungfu.c#L17100)

## `$007D` · `boss4Trick`

- **Read** [`$A49F`](kungfu.s#L3199) [C](kungfu.c#L4964) · [`$A4BC`](kungfu.s#L3213) [C](kungfu.c#L5003) · [`$A4F9`](kungfu.s#L3250) [C](kungfu.c#L5074) · [`$A57C`](kungfu.s#L3333) [C](kungfu.c#L5240) · [`$D11B`](kungfu.s#L9329) [C](kungfu.c#L15937) · [`$D1C7`](kungfu.s#L9425) [C](kungfu.c#L16136) · [`$D23F`](kungfu.s#L9490) [C](kungfu.c#L16251) · [`$D840`](kungfu.s#L10411) [C](kungfu.c#L17949) · [`$D910`](kungfu.s#L10527) [C](kungfu.c#L18163) · [`$D98F`](kungfu.s#L10602) [C](kungfu.c#L18304) · [`$D99C`](kungfu.s#L10613) [C](kungfu.c#L18328) · [`$D9A8`](kungfu.s#L10619) [C](kungfu.c#L18342) · [`$D9F6`](kungfu.s#L10663) [C](kungfu.c#L18414)
- **Read, modify and write** [`$D857`](kungfu.s#L10423) [C](kungfu.c#L17965) · [`$D8ED`](kungfu.s#L10503) [C](kungfu.c#L18112) · [`$D92A`](kungfu.s#L10540) [C](kungfu.c#L18187) · [`$D999`](kungfu.s#L10608) [C](kungfu.c#L18317)
- **Write** [`$C28D`](kungfu.s#L7395) [C](kungfu.c#L12525) · [`$D143`](kungfu.s#L9348) [C](kungfu.c#L15980) · [`$D211`](kungfu.s#L9458) [C](kungfu.c#L16197) · [`$D22F`](kungfu.s#L9479) [C](kungfu.c#L16234) · [`$D895`](kungfu.s#L10461) [C](kungfu.c#L18050) · [`$D9B3`](kungfu.s#L10624) [C](kungfu.c#L18351) · [`$DA04`](kungfu.s#L10669) [C](kungfu.c#L18428)

## `$007E` · `bossActive`

- **Read** [`$A667`](kungfu.s#L3464) [C](kungfu.c#L5494) · [`$A7D9`](kungfu.s#L3683) [C](kungfu.c#L5946) · [`$A93E`](kungfu.s#L3911) [C](kungfu.c#L6361) · [`$A95B`](kungfu.s#L3929) [C](kungfu.c#L6405) · [`$ACEC`](kungfu.s#L4462) [C](kungfu.c#L7423) · [`$AD34`](kungfu.s#L4503) [C](kungfu.c#L7516) · [`$D75F`](kungfu.s#L10287) [C](kungfu.c#L17709) · [`$D787`](kungfu.s#L10307) [C](kungfu.c#L17749)
- **Write** [`$85C1`](kungfu.s#L1236) [C](kungfu.c#L2075) · [`$A967`](kungfu.s#L3935) [C](kungfu.c#L6419) · [`$B24F`](kungfu.s#L5289) [C](kungfu.c#L9038)

## `$007F` · `boss5JumpStep`

- **Read** [`$D44D`](kungfu.s#L9811) [C](kungfu.c#L16814)
- **Read, modify and write** [`$D449`](kungfu.s#L9809) [C](kungfu.c#L16808)
- **Write** [`$D3DA`](kungfu.s#L9733) [C](kungfu.c#L16676)

## `$0080` · `objState`

- **Read** [`$A996`](kungfu.s#L3962) [C](kungfu.c#L6471) · [`$AA2B`](kungfu.s#L4050) [C](kungfu.c#L6630) · [`$ACD6`](kungfu.s#L4444) [C](kungfu.c#L7384) · [`$ACF1`](kungfu.s#L4466) [C](kungfu.c#L7430) · [`$AD02`](kungfu.s#L4477) [C](kungfu.c#L7452) · [`$AD11`](kungfu.s#L4484) [C](kungfu.c#L7467) · [`$AD44`](kungfu.s#L4511) [C](kungfu.c#L7536) · [`$AE4B`](kungfu.s#L4667) [C](kungfu.c#L7838) · [`$B1A1`](kungfu.s#L5161) [C](kungfu.c#L8803) · [`$B1C9`](kungfu.s#L5188) [C](kungfu.c#L8850) · [`$B283`](kungfu.s#L5316) [C](kungfu.c#L9093) · [`$B2D1`](kungfu.s#L5359) [C](kungfu.c#L9155) · [`$BE73`](kungfu.s#L6788) [C](kungfu.c#L11383) · [`$BF15`](kungfu.s#L6879) [C](kungfu.c#L11536) · [`$C231`](kungfu.s#L7348) [C](kungfu.c#L12409) · [`$C23B`](kungfu.s#L7353) [C](kungfu.c#L12422) · [`$C241`](kungfu.s#L7357) [C](kungfu.c#L12429) · [`$C351`](kungfu.s#L7509) [C](kungfu.c#L12755) · [`$C380`](kungfu.s#L7535) [C](kungfu.c#L12818) · [`$C9CC`](kungfu.s#L8429) [C](kungfu.c#L14441) · [`$C9F7`](kungfu.s#L8449) [C](kungfu.c#L14480) · [`$CA72`](kungfu.s#L8514) [C](kungfu.c#L14609) · [`$D907`](kungfu.s#L10519) [C](kungfu.c#L18146) · [`$D97F`](kungfu.s#L10591) [C](kungfu.c#L18284)
- **Write** [`$83F2`](kungfu.s#L969) [C](kungfu.c#L1629) · [`$A704`](kungfu.s#L3559) [C](kungfu.c#L5692) · [`$AAA1`](kungfu.s#L4117) [C](kungfu.c#L6771) · [`$AB1D`](kungfu.s#L4188) [C](kungfu.c#L6900) · [`$AC07`](kungfu.s#L4327) [C](kungfu.c#L7162) · [`$AC99`](kungfu.s#L4406) [C](kungfu.c#L7307) · [`$AE4D`](kungfu.s#L4668) [C](kungfu.c#L7839) · [`$AEA7`](kungfu.s#L4724) [C](kungfu.c#L7930) · [`$B1A5`](kungfu.s#L5164) [C](kungfu.c#L8806) · [`$B1CD`](kungfu.s#L5191) [C](kungfu.c#L8853) · [`$B29A`](kungfu.s#L5328) [C](kungfu.c#L9108) · [`$B84B`](kungfu.s#L6099) [C](kungfu.c#L10387) · [`$BB4E`](kungfu.s#L6537) [C](kungfu.c#L11152) · [`$C9FB`](kungfu.s#L8451) [C](kungfu.c#L14482) · [`$CA76`](kungfu.s#L8516) [C](kungfu.c#L14611) · [`$D1F5`](kungfu.s#L9446) [C](kungfu.c#L16181) · [`$D909`](kungfu.s#L10520) [C](kungfu.c#L18147) · [`$D981`](kungfu.s#L10592) [C](kungfu.c#L18285) · [`$DA71`](kungfu.s#L10731) [C](kungfu.c#L18545)

## `$0087` · `objType`

- **Read** [`$A69F`](kungfu.s#L3499) [C](kungfu.c#L5570) · [`$A990`](kungfu.s#L3959) [C](kungfu.c#L6464) · [`$AB01`](kungfu.s#L4172) [C](kungfu.c#L6872) · [`$AB76`](kungfu.s#L4240) [C](kungfu.c#L6996) · [`$ACF5`](kungfu.s#L4468) [C](kungfu.c#L7436) · [`$AD15`](kungfu.s#L4486) [C](kungfu.c#L7473) · [`$AD6F`](kungfu.s#L4539) [C](kungfu.c#L7596) · [`$AD7A`](kungfu.s#L4545) [C](kungfu.c#L7606) · [`$AE61`](kungfu.s#L4680) [C](kungfu.c#L7858) · [`$AE6E`](kungfu.s#L4688) [C](kungfu.c#L7874) · [`$B276`](kungfu.s#L5309) [C](kungfu.c#L9078) · [`$B2D9`](kungfu.s#L5363) [C](kungfu.c#L9167) · [`$B4CF`](kungfu.s#L5632) [C](kungfu.c#L9596) · [`$B88B`](kungfu.s#L6138) [C](kungfu.c#L10465) · [`$C135`](kungfu.s#L7200) [C](kungfu.c#L12152) · [`$C17D`](kungfu.s#L7239) [C](kungfu.c#L12205) · [`$C235`](kungfu.s#L7350) [C](kungfu.c#L12415) · [`$C258`](kungfu.s#L7367) [C](kungfu.c#L12459) · [`$C276`](kungfu.s#L7384) [C](kungfu.c#L12502) · [`$C29A`](kungfu.s#L7403) [C](kungfu.c#L12544) · [`$C2B8`](kungfu.s#L7418) [C](kungfu.c#L12577) · [`$C2F8`](kungfu.s#L7450) [C](kungfu.c#L12640) · [`$C322`](kungfu.s#L7482) [C](kungfu.c#L12710) · [`$C336`](kungfu.s#L7494) [C](kungfu.c#L12725) · [`$C358`](kungfu.s#L7514) [C](kungfu.c#L12765) · [`$C370`](kungfu.s#L7526) [C](kungfu.c#L12798) · [`$C391`](kungfu.s#L7545) [C](kungfu.c#L12839) · [`$C3F5`](kungfu.s#L7602) [C](kungfu.c#L12945) · [`$C40F`](kungfu.s#L7616) [C](kungfu.c#L12977) · [`$C497`](kungfu.s#L7691) [C](kungfu.c#L13121) · [`$C4BE`](kungfu.s#L7712) [C](kungfu.c#L13168) · [`$C550`](kungfu.s#L7794) [C](kungfu.c#L13313) · [`$C56A`](kungfu.s#L7807) [C](kungfu.c#L13326) · [`$C585`](kungfu.s#L7821) [C](kungfu.c#L13355) · [`$C5D4`](kungfu.s#L7868) [C](kungfu.c#L13423)
- **Read, modify and write** [`$B19F`](kungfu.s#L5159) [C](kungfu.c#L8798)
- **Write** [`$83FE`](kungfu.s#L975) [C](kungfu.c#L1635) · [`$AA97`](kungfu.s#L4111) [C](kungfu.c#L6765) · [`$AB36`](kungfu.s#L4202) [C](kungfu.c#L6920) · [`$AB90`](kungfu.s#L4259) [C](kungfu.c#L7039) · [`$AC9D`](kungfu.s#L4408) [C](kungfu.c#L7309) · [`$B186`](kungfu.s#L5145) [C](kungfu.c#L8773) · [`$B1D2`](kungfu.s#L5198) [C](kungfu.c#L8866) · [`$B29C`](kungfu.s#L5329) [C](kungfu.c#L9109) · [`$B852`](kungfu.s#L6103) [C](kungfu.c#L10391) · [`$BB4A`](kungfu.s#L6535) [C](kungfu.c#L11150) · [`$D1F1`](kungfu.s#L9444) [C](kungfu.c#L16179) · [`$DA75`](kungfu.s#L10733) [C](kungfu.c#L18547)

## `$008E` · `objX`

- **Read** [`$A625`](kungfu.s#L3424) [C](kungfu.c#L5412) · [`$ACC3`](kungfu.s#L4429) [C](kungfu.c#L7350) · [`$AD53`](kungfu.s#L4521) [C](kungfu.c#L7553) · [`$AE0F`](kungfu.s#L4632) [C](kungfu.c#L7786) · [`$AE19`](kungfu.s#L4637) [C](kungfu.c#L7795) · [`$B307`](kungfu.s#L5390) [C](kungfu.c#L9226) · [`$B3B6`](kungfu.s#L5482) [C](kungfu.c#L9367) · [`$B3EF`](kungfu.s#L5512) [C](kungfu.c#L9404) · [`$B456`](kungfu.s#L5561) [C](kungfu.c#L9471) · [`$B484`](kungfu.s#L5588) [C](kungfu.c#L9510) · [`$B4AC`](kungfu.s#L5611) [C](kungfu.c#L9550) · [`$B507`](kungfu.s#L5661) [C](kungfu.c#L9642) · [`$B598`](kungfu.s#L5735) [C](kungfu.c#L9758) · [`$B5F1`](kungfu.s#L5785) [C](kungfu.c#L9838) · [`$B656`](kungfu.s#L5846) [C](kungfu.c#L9949) · [`$B65C`](kungfu.s#L5850) [C](kungfu.c#L9956) · [`$B72C`](kungfu.s#L5935) [C](kungfu.c#L10087) · [`$B747`](kungfu.s#L5950) [C](kungfu.c#L10113) · [`$BEC1`](kungfu.s#L6834) [C](kungfu.c#L11475) · [`$C127`](kungfu.s#L7193) [C](kungfu.c#L12145) · [`$C16B`](kungfu.s#L7231) [C](kungfu.c#L12197) · [`$C174`](kungfu.s#L7235) [C](kungfu.c#L12201) · [`$C2C7`](kungfu.s#L7427) [C](kungfu.c#L12597) · [`$C2E6`](kungfu.s#L7439) [C](kungfu.c#L12613) · [`$C444`](kungfu.s#L7647) [C](kungfu.c#L13048) · [`$C44C`](kungfu.s#L7651) [C](kungfu.c#L13052) · [`$C5C7`](kungfu.s#L7862) [C](kungfu.c#L13417) · [`$CA8C`](kungfu.s#L8529) [C](kungfu.c#L14627) · [`$D9EA`](kungfu.s#L10657) [C](kungfu.c#L18397)
- **Write** [`$840A`](kungfu.s#L981) [C](kungfu.c#L1641) · [`$BB6C`](kungfu.s#L6552) [C](kungfu.c#L11171) · [`$D60C`](kungfu.s#L10099) [C](kungfu.c#L17338)

## `$009F` · `objXHi`

- **Read** [`$AA2F`](kungfu.s#L4052) [C](kungfu.c#L6636) · [`$ACBA`](kungfu.s#L4424) [C](kungfu.c#L7337) · [`$AD4D`](kungfu.s#L4517) [C](kungfu.c#L7545) · [`$AE01`](kungfu.s#L4624) [C](kungfu.c#L7774) · [`$B1E3`](kungfu.s#L5211) [C](kungfu.c#L8885) · [`$B303`](kungfu.s#L5388) [C](kungfu.c#L9224) · [`$B37D`](kungfu.s#L5459) [C](kungfu.c#L9340) · [`$B3EB`](kungfu.s#L5510) [C](kungfu.c#L9402) · [`$B42F`](kungfu.s#L5544) [C](kungfu.c#L9450) · [`$B480`](kungfu.s#L5586) [C](kungfu.c#L9508) · [`$B4E7`](kungfu.s#L5645) [C](kungfu.c#L9616) · [`$B594`](kungfu.s#L5733) [C](kungfu.c#L9756) · [`$B5ED`](kungfu.s#L5783) [C](kungfu.c#L9836) · [`$B62A`](kungfu.s#L5818) [C](kungfu.c#L9894) · [`$B714`](kungfu.s#L5922) [C](kungfu.c#L10066) · [`$BDED`](kungfu.s#L6713) [C](kungfu.c#L11225) · [`$C226`](kungfu.s#L7343) [C](kungfu.c#L12396) · [`$C34B`](kungfu.s#L7506) [C](kungfu.c#L12748) · [`$DA10`](kungfu.s#L10676) [C](kungfu.c#L18437)
- **Read, modify and write** [`$D610`](kungfu.s#L10101) [C](kungfu.c#L17344)
- **Write** [`$83F6`](kungfu.s#L971) [C](kungfu.c#L1631) · [`$B298`](kungfu.s#L5327) [C](kungfu.c#L9107) · [`$BB68`](kungfu.s#L6550) [C](kungfu.c#L11169) · [`$D605`](kungfu.s#L10095) [C](kungfu.c#L17334)

## `$00B0` · `objY`

- **Read** [`$ADC7`](kungfu.s#L4591) [C](kungfu.c#L7705) · [`$AEC8`](kungfu.s#L4746) [C](kungfu.c#L7968) · [`$AF4A`](kungfu.s#L4815) [C](kungfu.c#L8096) · [`$AF9D`](kungfu.s#L4863) [C](kungfu.c#L8202) · [`$B088`](kungfu.s#L5000) [C](kungfu.c#L8475) · [`$B313`](kungfu.s#L5397) [C](kungfu.c#L9240) · [`$B385`](kungfu.s#L5463) [C](kungfu.c#L9348) · [`$B3E7`](kungfu.s#L5508) [C](kungfu.c#L9400) · [`$B48F`](kungfu.s#L5594) [C](kungfu.c#L9523) · [`$B588`](kungfu.s#L5727) [C](kungfu.c#L9750) · [`$B632`](kungfu.s#L5825) [C](kungfu.c#L9906) · [`$B719`](kungfu.s#L5926) [C](kungfu.c#L10074) · [`$B80A`](kungfu.s#L6065) [C](kungfu.c#L10315) · [`$B8F7`](kungfu.s#L6202) [C](kungfu.c#L10596) · [`$C13F`](kungfu.s#L7206) [C](kungfu.c#L12158) · [`$C154`](kungfu.s#L7218) [C](kungfu.c#L12181) · [`$C183`](kungfu.s#L7242) [C](kungfu.c#L12208) · [`$C1A4`](kungfu.s#L7262) [C](kungfu.c#L12249) · [`$C3D1`](kungfu.s#L7585) [C](kungfu.c#L12920) · [`$C5DA`](kungfu.s#L7871) [C](kungfu.c#L13430) · [`$C5E4`](kungfu.s#L7877) [C](kungfu.c#L13443) · [`$C7A6`](kungfu.s#L8139) [C](kungfu.c#L13901) · [`$C9F2`](kungfu.s#L8446) [C](kungfu.c#L14474) · [`$CA80`](kungfu.s#L8522) [C](kungfu.c#L14620)
- **Write** [`$8404`](kungfu.s#L978) [C](kungfu.c#L1638) · [`$8C85`](kungfu.s#L2218) [C](kungfu.c#L4007) · [`$AAA5`](kungfu.s#L4119) [C](kungfu.c#L6773) · [`$AC0F`](kungfu.s#L4331) [C](kungfu.c#L7166) · [`$AC7B`](kungfu.s#L4391) [C](kungfu.c#L7285) · [`$B1C7`](kungfu.s#L5185) [C](kungfu.c#L8844) · [`$B817`](kungfu.s#L6072) [C](kungfu.c#L10330) · [`$BB52`](kungfu.s#L6539) [C](kungfu.c#L11154) · [`$C7A8`](kungfu.s#L8140) [C](kungfu.c#L13902) · [`$CA70`](kungfu.s#L8513) [C](kungfu.c#L14608) · [`$CB1F`](kungfu.s#L8607) [C](kungfu.c#L14762) · [`$CB2C`](kungfu.s#L8616) [C](kungfu.c#L14774) · [`$CB3B`](kungfu.s#L8626) [C](kungfu.c#L14787) · [`$CB4D`](kungfu.s#L8638) [C](kungfu.c#L14802) · [`$D1F9`](kungfu.s#L9448) [C](kungfu.c#L16183) · [`$DA89`](kungfu.s#L10743) [C](kungfu.c#L18561)

## `$00B7` · `objPose`

- **Read** [`$B04F`](kungfu.s#L4966) [C](kungfu.c#L8406) · [`$B1F0`](kungfu.s#L5218) [C](kungfu.c#L8900) · [`$B1FE`](kungfu.s#L5226) [C](kungfu.c#L8915) · [`$B2DD`](kungfu.s#L5365) [C](kungfu.c#L9173) · [`$B325`](kungfu.s#L5407) [C](kungfu.c#L9250) · [`$B46D`](kungfu.s#L5575) [C](kungfu.c#L9490) · [`$B639`](kungfu.s#L5829) [C](kungfu.c#L9910) · [`$B882`](kungfu.s#L6129) [C](kungfu.c#L10447) · [`$BDF5`](kungfu.s#L6718) [C](kungfu.c#L11237) · [`$BE54`](kungfu.s#L6771) [C](kungfu.c#L11342) · [`$BE8E`](kungfu.s#L6806) [C](kungfu.c#L11422) · [`$BF42`](kungfu.s#L6904) [C](kungfu.c#L11590) · [`$D29D`](kungfu.s#L9542) [C](kungfu.c#L16349) · [`$D4F0`](kungfu.s#L9917) [C](kungfu.c#L17014)
- **Read, modify and write** [`$A642`](kungfu.s#L3439) [C](kungfu.c#L5442) · [`$AE79`](kungfu.s#L4694) [C](kungfu.c#L7884)
- **Write** [`$8C7A`](kungfu.s#L2212) [C](kungfu.c#L4001) · [`$A623`](kungfu.s#L3423) [C](kungfu.c#L5411) · [`$AD83`](kungfu.s#L4549) [C](kungfu.c#L7614) · [`$AE47`](kungfu.s#L4665) [C](kungfu.c#L7836) · [`$AE75`](kungfu.s#L4691) [C](kungfu.c#L7881) · [`$AE82`](kungfu.s#L4704) [C](kungfu.c#L7900) · [`$B053`](kungfu.s#L4968) [C](kungfu.c#L8408) · [`$B182`](kungfu.s#L5143) [C](kungfu.c#L8771) · [`$B1DD`](kungfu.s#L5207) [C](kungfu.c#L8878) · [`$B1F4`](kungfu.s#L5220) [C](kungfu.c#L8902) · [`$B202`](kungfu.s#L5228) [C](kungfu.c#L8917) · [`$B29E`](kungfu.s#L5330) [C](kungfu.c#L9110) · [`$B84E`](kungfu.s#L6101) [C](kungfu.c#L10389) · [`$B886`](kungfu.s#L6131) [C](kungfu.c#L10449) · [`$BB5E`](kungfu.s#L6545) [C](kungfu.c#L11160) · [`$BDF9`](kungfu.s#L6720) [C](kungfu.c#L11239) · [`$BE35`](kungfu.s#L6751) [C](kungfu.c#L11303) · [`$BE4C`](kungfu.s#L6765) [C](kungfu.c#L11329) · [`$BEA2`](kungfu.s#L6815) [C](kungfu.c#L11439) · [`$BF08`](kungfu.s#L6870) [C](kungfu.c#L11521) · [`$BF12`](kungfu.s#L6876) [C](kungfu.c#L11530) · [`$BF4A`](kungfu.s#L6908) [C](kungfu.c#L11598) · [`$BFAD`](kungfu.s#L6969) [C](kungfu.c#L11733) · [`$CA0D`](kungfu.s#L8462) [C](kungfu.c#L14503) · [`$CA15`](kungfu.s#L8466) [C](kungfu.c#L14511) · [`$CA28`](kungfu.s#L8476) [C](kungfu.c#L14535) · [`$CA3E`](kungfu.s#L8487) [C](kungfu.c#L14557) · [`$CA48`](kungfu.s#L8493) [C](kungfu.c#L14570) · [`$CA5E`](kungfu.s#L8504) [C](kungfu.c#L14592) · [`$CA7D`](kungfu.s#L8519) [C](kungfu.c#L14614) · [`$D1ED`](kungfu.s#L9442) [C](kungfu.c#L16177) · [`$D238`](kungfu.s#L9483) [C](kungfu.c#L16238) · [`$D289`](kungfu.s#L9530) [C](kungfu.c#L16323) · [`$D291`](kungfu.s#L9535) [C](kungfu.c#L16331) · [`$D2A1`](kungfu.s#L9544) [C](kungfu.c#L16351) · [`$D2ED`](kungfu.s#L9589) [C](kungfu.c#L16431) · [`$D4F4`](kungfu.s#L9919) [C](kungfu.c#L17016)

## `$00BE` · `difficulty`

- **Read** [`$86FD`](kungfu.s#L1410) [C](kungfu.c#L2364) · [`$AAD8`](kungfu.s#L4149) [C](kungfu.c#L6828) · [`$AB05`](kungfu.s#L4174) [C](kungfu.c#L6878) · [`$AC11`](kungfu.s#L4332) [C](kungfu.c#L7167) · [`$BDC4`](kungfu.s#L6689) [C](kungfu.c#L11181) · [`$C063`](kungfu.s#L7070) [C](kungfu.c#L11935) · [`$CFFD`](kungfu.s#L9163) [C](kungfu.c#L15589) · [`$D183`](kungfu.s#L9384) [C](kungfu.c#L16066) · [`$D25B`](kungfu.s#L9505) [C](kungfu.c#L16285) · [`$D3B1`](kungfu.s#L9708) [C](kungfu.c#L16633) · [`$D51A`](kungfu.s#L9939) [C](kungfu.c#L17056) · [`$D5AF`](kungfu.s#L10038) [C](kungfu.c#L17243) · [`$D5DE`](kungfu.s#L10068) [C](kungfu.c#L17286) · [`$D658`](kungfu.s#L10140) [C](kungfu.c#L17424)
- **Write** [`$852E`](kungfu.s#L1147) [C](kungfu.c#L1931)

## `$00C0` · `objFacing`

- **Read** [`$AE07`](kungfu.s#L4628) [C](kungfu.c#L7782) · [`$AE27`](kungfu.s#L4649) [C](kungfu.c#L7813) · [`$AE52`](kungfu.s#L4671) [C](kungfu.c#L7842) · [`$AF85`](kungfu.s#L4848) [C](kungfu.c#L8169) · [`$AF91`](kungfu.s#L4855) [C](kungfu.c#L8187) · [`$AFD8`](kungfu.s#L4899) [C](kungfu.c#L8267) · [`$B01D`](kungfu.s#L4940) [C](kungfu.c#L8348) · [`$B0B7`](kungfu.s#L5020) [C](kungfu.c#L8509) · [`$B0CE`](kungfu.s#L5034) [C](kungfu.c#L8539) · [`$B0D4`](kungfu.s#L5038) [C](kungfu.c#L8546) · [`$B0DA`](kungfu.s#L5041) [C](kungfu.c#L8553) · [`$B0EC`](kungfu.s#L5052) [C](kungfu.c#L8574) · [`$B216`](kungfu.s#L5245) [C](kungfu.c#L8950) · [`$B2F8`](kungfu.s#L5381) [C](kungfu.c#L9210) · [`$B474`](kungfu.s#L5579) [C](kungfu.c#L9494) · [`$B4A4`](kungfu.s#L5606) [C](kungfu.c#L9538) · [`$B4D4`](kungfu.s#L5634) [C](kungfu.c#L9598) · [`$B4EB`](kungfu.s#L5647) [C](kungfu.c#L9618) · [`$B63F`](kungfu.s#L5832) [C](kungfu.c#L9913) · [`$B652`](kungfu.s#L5844) [C](kungfu.c#L9943) · [`$B71D`](kungfu.s#L5928) [C](kungfu.c#L10076) · [`$B843`](kungfu.s#L6095) [C](kungfu.c#L10383) · [`$B85A`](kungfu.s#L6108) [C](kungfu.c#L10400) · [`$BE0E`](kungfu.s#L6731) [C](kungfu.c#L11261) · [`$BE1F`](kungfu.s#L6740) [C](kungfu.c#L11281) · [`$BEAC`](kungfu.s#L6821) [C](kungfu.c#L11452) · [`$BEFA`](kungfu.s#L6864) [C](kungfu.c#L11515) · [`$BF38`](kungfu.s#L6897) [C](kungfu.c#L11573) · [`$BF3C`](kungfu.s#L6899) [C](kungfu.c#L11579) · [`$BF78`](kungfu.s#L6938) [C](kungfu.c#L11664) · [`$BF90`](kungfu.s#L6951) [C](kungfu.c#L11695) · [`$C2BE`](kungfu.s#L7421) [C](kungfu.c#L12584) · [`$C43E`](kungfu.s#L7644) [C](kungfu.c#L13045) · [`$C5C2`](kungfu.s#L7859) [C](kungfu.c#L13414) · [`$CAC6`](kungfu.s#L8558) [C](kungfu.c#L14679) · [`$D2AC`](kungfu.s#L9550) [C](kungfu.c#L16360) · [`$D935`](kungfu.s#L10550) [C](kungfu.c#L18203) · [`$D9C2`](kungfu.s#L10633) [C](kungfu.c#L18367) · [`$DA8B`](kungfu.s#L10744) [C](kungfu.c#L18562) · [`$DAC6`](kungfu.s#L10782) [C](kungfu.c#L18624)
- **Read, modify and write** [`$BE79`](kungfu.s#L6791) [C](kungfu.c#L11390)
- **Write** [`$83FA`](kungfu.s#L973) [C](kungfu.c#L1633) · [`$A9A4`](kungfu.s#L3969) [C](kungfu.c#L6486) · [`$AA9B`](kungfu.s#L4113) [C](kungfu.c#L6767) · [`$ACAE`](kungfu.s#L4415) [C](kungfu.c#L7316) · [`$AD4B`](kungfu.s#L4515) [C](kungfu.c#L7540) · [`$AD78`](kungfu.s#L4544) [C](kungfu.c#L7605) · [`$AFDC`](kungfu.s#L4901) [C](kungfu.c#L8269) · [`$B0D0`](kungfu.s#L5035) [C](kungfu.c#L8540) · [`$B1AA`](kungfu.s#L5168) [C](kungfu.c#L8813) · [`$B2A5`](kungfu.s#L5333) [C](kungfu.c#L9113) · [`$B847`](kungfu.s#L6097) [C](kungfu.c#L10385) · [`$BE71`](kungfu.s#L6787) [C](kungfu.c#L11382) · [`$BEFE`](kungfu.s#L6866) [C](kungfu.c#L11517) · [`$BF40`](kungfu.s#L6902) [C](kungfu.c#L11585) · [`$BFA9`](kungfu.s#L6966) [C](kungfu.c#L11727) · [`$D1E5`](kungfu.s#L9438) [C](kungfu.c#L16173) · [`$D9D0`](kungfu.s#L10640) [C](kungfu.c#L18374) · [`$DA79`](kungfu.s#L10735) [C](kungfu.c#L18549)

## `$00C7` · `objStep`

- **Read** [`$B10C`](kungfu.s#L5071) [C](kungfu.c#L8618) · [`$B121`](kungfu.s#L5082) [C](kungfu.c#L8643) · [`$B14A`](kungfu.s#L5105) [C](kungfu.c#L8696) · [`$B15D`](kungfu.s#L5118) [C](kungfu.c#L8726) · [`$B344`](kungfu.s#L5425) [C](kungfu.c#L9275) · [`$B4E0`](kungfu.s#L5641) [C](kungfu.c#L9612) · [`$C43A`](kungfu.s#L7642) [C](kungfu.c#L13039) · [`$D8FB`](kungfu.s#L10513) [C](kungfu.c#L18132) · [`$D973`](kungfu.s#L10585) [C](kungfu.c#L18270)
- **Read, modify and write** [`$B11F`](kungfu.s#L5081) [C](kungfu.c#L8642) · [`$B148`](kungfu.s#L5104) [C](kungfu.c#L8695) · [`$B164`](kungfu.s#L5121) [C](kungfu.c#L8729) · [`$D8F9`](kungfu.s#L10512) [C](kungfu.c#L18131) · [`$D971`](kungfu.s#L10584) [C](kungfu.c#L18269)
- **Write** [`$B145`](kungfu.s#L5101) [C](kungfu.c#L8689) · [`$B173`](kungfu.s#L5129) [C](kungfu.c#L8744) · [`$B189`](kungfu.s#L5147) [C](kungfu.c#L8775) · [`$B19D`](kungfu.s#L5158) [C](kungfu.c#L8797) · [`$B1B9`](kungfu.s#L5178) [C](kungfu.c#L8834) · [`$B2A0`](kungfu.s#L5331) [C](kungfu.c#L9111) · [`$D925`](kungfu.s#L10538) [C](kungfu.c#L18185) · [`$D98A`](kungfu.s#L10600) [C](kungfu.c#L18302)

## `$00CE` · `objWorldX`

- **Read** [`$ABF4`](kungfu.s#L4315) [C](kungfu.c#L7140) · [`$AD3E`](kungfu.s#L4508) [C](kungfu.c#L7529) · [`$ADBF`](kungfu.s#L4586) [C](kungfu.c#L7693) · [`$AF89`](kungfu.s#L4850) [C](kungfu.c#L8175) · [`$AF95`](kungfu.s#L4857) [C](kungfu.c#L8193) · [`$B02B`](kungfu.s#L4946) [C](kungfu.c#L8362) · [`$B03B`](kungfu.s#L4954) [C](kungfu.c#L8381) · [`$B077`](kungfu.s#L4991) [C](kungfu.c#L8459) · [`$B227`](kungfu.s#L5261) [C](kungfu.c#L8983) · [`$B868`](kungfu.s#L6115) [C](kungfu.c#L10415) · [`$B878`](kungfu.s#L6123) [C](kungfu.c#L10434) · [`$B8E6`](kungfu.s#L6193) [C](kungfu.c#L10580) · [`$B9E0`](kungfu.s#L6328) [C](kungfu.c#L10801) · [`$BA28`](kungfu.s#L6370) [C](kungfu.c#L10867) · [`$BE29`](kungfu.s#L6745) [C](kungfu.c#L11294) · [`$BE3C`](kungfu.s#L6756) [C](kungfu.c#L11315) · [`$D2DD`](kungfu.s#L9577) [C](kungfu.c#L16413) · [`$D607`](kungfu.s#L10096) [C](kungfu.c#L17335) · [`$D95F`](kungfu.s#L10574) [C](kungfu.c#L18249) · [`$D9C6`](kungfu.s#L10635) [C](kungfu.c#L18369) · [`$DA8F`](kungfu.s#L10746) [C](kungfu.c#L18568) · [`$DA9C`](kungfu.s#L10754) [C](kungfu.c#L18583) · [`$DABC`](kungfu.s#L10778) [C](kungfu.c#L18620)
- **Read, modify and write** [`$8B69`](kungfu.s#L2048) [C](kungfu.c#L3667)
- **Write** [`$8C81`](kungfu.s#L2216) [C](kungfu.c#L4005) · [`$AAB8`](kungfu.s#L4130) [C](kungfu.c#L6791) · [`$ABDB`](kungfu.s#L4302) [C](kungfu.c#L7112) · [`$AC80`](kungfu.s#L4393) [C](kungfu.c#L7287) · [`$ADC1`](kungfu.s#L4587) [C](kungfu.c#L7694) · [`$AE5B`](kungfu.s#L4676) [C](kungfu.c#L7847) · [`$B229`](kungfu.s#L5262) [C](kungfu.c#L8984) · [`$BB5A`](kungfu.s#L6543) [C](kungfu.c#L11158) · [`$D2CF`](kungfu.s#L9570) [C](kungfu.c#L16398) · [`$D2E9`](kungfu.s#L9586) [C](kungfu.c#L16428) · [`$D957`](kungfu.s#L10570) [C](kungfu.c#L18241) · [`$D9D4`](kungfu.s#L10642) [C](kungfu.c#L18376) · [`$DA69`](kungfu.s#L10727) [C](kungfu.c#L18541) · [`$DA94`](kungfu.s#L10749) [C](kungfu.c#L18571) · [`$DAA1`](kungfu.s#L10757) [C](kungfu.c#L18586)

## `$00DF` · `objWorldXHi`

- **Read** [`$ABE1`](kungfu.s#L4305) [C](kungfu.c#L7115) · [`$ABED`](kungfu.s#L4312) [C](kungfu.c#L7133) · [`$ABF0`](kungfu.s#L4313) [C](kungfu.c#L7134) · [`$AD38`](kungfu.s#L4505) [C](kungfu.c#L7522) · [`$AF7D`](kungfu.s#L4844) [C](kungfu.c#L8157) · [`$B024`](kungfu.s#L4943) [C](kungfu.c#L8355) · [`$B034`](kungfu.s#L4951) [C](kungfu.c#L8374) · [`$B073`](kungfu.s#L4989) [C](kungfu.c#L8457) · [`$B861`](kungfu.s#L6112) [C](kungfu.c#L10408) · [`$B871`](kungfu.s#L6120) [C](kungfu.c#L10427) · [`$B8E2`](kungfu.s#L6191) [C](kungfu.c#L10578) · [`$B9E8`](kungfu.s#L6332) [C](kungfu.c#L10805) · [`$BA11`](kungfu.s#L6357) [C](kungfu.c#L10848) · [`$BA19`](kungfu.s#L6362) [C](kungfu.c#L10857) · [`$BE12`](kungfu.s#L6733) [C](kungfu.c#L11267) · [`$BE23`](kungfu.s#L6742) [C](kungfu.c#L11287) · [`$BE38`](kungfu.s#L6754) [C](kungfu.c#L11309) · [`$C9C6`](kungfu.s#L8425) [C](kungfu.c#L14434) · [`$D2D1`](kungfu.s#L9571) [C](kungfu.c#L16399) · [`$D2D7`](kungfu.s#L9574) [C](kungfu.c#L16406) · [`$D600`](kungfu.s#L10092) [C](kungfu.c#L17331) · [`$D916`](kungfu.s#L10530) [C](kungfu.c#L18170) · [`$D959`](kungfu.s#L10571) [C](kungfu.c#L18242) · [`$D9CA`](kungfu.s#L10637) [C](kungfu.c#L18371) · [`$DAC1`](kungfu.s#L10780) [C](kungfu.c#L18622)
- **Read, modify and write** [`$AABC`](kungfu.s#L4132) [C](kungfu.c#L6797) · [`$ABB1`](kungfu.s#L4277) [C](kungfu.c#L7068) · [`$ABD5`](kungfu.s#L4298) [C](kungfu.c#L7105) · [`$ADBC`](kungfu.s#L4583) [C](kungfu.c#L7687) · [`$ADC5`](kungfu.s#L4589) [C](kungfu.c#L7700) · [`$AE2B`](kungfu.s#L4651) [C](kungfu.c#L7819) · [`$AE5F`](kungfu.s#L4678) [C](kungfu.c#L7853) · [`$B224`](kungfu.s#L5258) [C](kungfu.c#L8977) · [`$B22D`](kungfu.s#L5264) [C](kungfu.c#L8990) · [`$DA98`](kungfu.s#L10751) [C](kungfu.c#L18577) · [`$DAA5`](kungfu.s#L10759) [C](kungfu.c#L18592)
- **Write** [`$8C7D`](kungfu.s#L2214) [C](kungfu.c#L4003) · [`$AAB0`](kungfu.s#L4126) [C](kungfu.c#L6787) · [`$AB99`](kungfu.s#L4264) [C](kungfu.c#L7044) · [`$ABFF`](kungfu.s#L4321) [C](kungfu.c#L7149) · [`$AC85`](kungfu.s#L4395) [C](kungfu.c#L7289) · [`$AE25`](kungfu.s#L4648) [C](kungfu.c#L7812) · [`$B294`](kungfu.s#L5325) [C](kungfu.c#L9105) · [`$BB56`](kungfu.s#L6541) [C](kungfu.c#L11156) · [`$D1FD`](kungfu.s#L9450) [C](kungfu.c#L16185) · [`$D2CB`](kungfu.s#L9568) [C](kungfu.c#L16396) · [`$D2E5`](kungfu.s#L9583) [C](kungfu.c#L16422) · [`$D2F2`](kungfu.s#L9596) [C](kungfu.c#L16444) · [`$D953`](kungfu.s#L10568) [C](kungfu.c#L18239) · [`$D9D8`](kungfu.s#L10644) [C](kungfu.c#L18378) · [`$DA6D`](kungfu.s#L10729) [C](kungfu.c#L18543)

## `$00F0` · `musicSq2Pos`

- **Read** [`$FBAA`](kungfu.s#L11366) [C](kungfu.c#L19633) · [`$FBD6`](kungfu.s#L11392) [C](kungfu.c#L19691)
- **Read, modify and write** [`$FBAC`](kungfu.s#L11367) [C](kungfu.c#L19634) · [`$FBD8`](kungfu.s#L11393) [C](kungfu.c#L19692)
- **Write** [`$FB6A`](kungfu.s#L11336) [C](kungfu.c#L19590) · [`$FBA3`](kungfu.s#L11362) [C](kungfu.c#L19622)

## `$00F1` · `sq1SfxPlaying`

- **Read** [`$F902`](kungfu.s#L11024) [C](kungfu.c#L19021)
- **Write** [`$F8E2`](kungfu.s#L11002) [C](kungfu.c#L18975) · [`$F8F4`](kungfu.s#L11016) [C](kungfu.c#L19002)

## `$00F2` · `sq2SfxPlaying`

- **Read** [`$F96D`](kungfu.s#L11091) [C](kungfu.c#L19149) · [`$FBDC`](kungfu.s#L11396) [C](kungfu.c#L19698) · [`$FC09`](kungfu.s#L11422) [C](kungfu.c#L19759)
- **Write** [`$F92A`](kungfu.s#L11050) [C](kungfu.c#L19078) · [`$F948`](kungfu.s#L11068) [C](kungfu.c#L19109) · [`$F95F`](kungfu.s#L11081) [C](kungfu.c#L19129)

## `$00F3` · `pausedSong`

- **Read** [`$FBBC`](kungfu.s#L11376) [C](kungfu.c#L19658)
- **Write** [`$FB4B`](kungfu.s#L11318) [C](kungfu.c#L19552)

## `$00F4` · `musicSq1Pos`

- **Read** [`$FC21`](kungfu.s#L11435) [C](kungfu.c#L19790) · [`$FC2A`](kungfu.s#L11439) [C](kungfu.c#L19802)
- **Read, modify and write** [`$FC2C`](kungfu.s#L11440) [C](kungfu.c#L19803)
- **Write** [`$FB8B`](kungfu.s#L11353) [C](kungfu.c#L19613)

## `$00F5` · `musicPlaying`

- **Read** [`$FB40`](kungfu.s#L11311) [C](kungfu.c#L19534) · [`$FB49`](kungfu.s#L11317) [C](kungfu.c#L19551) · [`$FBB6`](kungfu.s#L11373) [C](kungfu.c#L19651) · [`$FBF6`](kungfu.s#L11411) [C](kungfu.c#L19735) · [`$FC0D`](kungfu.s#L11425) [C](kungfu.c#L19766) · [`$FC54`](kungfu.s#L11462) [C](kungfu.c#L19853) · [`$FCA0`](kungfu.s#L11500) [C](kungfu.c#L19939) · [`$FCAB`](kungfu.s#L11507) [C](kungfu.c#L19956)
- **Write** [`$FB56`](kungfu.s#L11326) [C](kungfu.c#L19569) · [`$FBC4`](kungfu.s#L11383) [C](kungfu.c#L19671)

## `$00F6` · `sq1SfxTimer`

- **Read** [`$F89C`](kungfu.s#L10964) [C](kungfu.c#L18906) · [`$F8B3`](kungfu.s#L10977) [C](kungfu.c#L18925) · [`$F91D`](kungfu.s#L11042) [C](kungfu.c#L19060)
- **Read, modify and write** [`$F8DC`](kungfu.s#L10998) [C](kungfu.c#L18967)
- **Write** [`$F889`](kungfu.s#L10954) [C](kungfu.c#L18889) · [`$F8A8`](kungfu.s#L10971) [C](kungfu.c#L18916) · [`$F912`](kungfu.s#L11036) [C](kungfu.c#L19051)

## `$00F7` · `noteLenOffset`

- **Read** [`$FCE2`](kungfu.s#L11540) [C](kungfu.c#L20014)
- **Write** [`$FB77`](kungfu.s#L11345) [C](kungfu.c#L19605)

## `$00F8` · `musicTriPos`

- **Read** [`$FC68`](kungfu.s#L11472) [C](kungfu.c#L19877) · [`$FC71`](kungfu.s#L11476) [C](kungfu.c#L19889) · [`$FC8F`](kungfu.s#L11492) [C](kungfu.c#L19924)
- **Read, modify and write** [`$FC73`](kungfu.s#L11477) [C](kungfu.c#L19890) · [`$FC91`](kungfu.s#L11493) [C](kungfu.c#L19925)
- **Write** [`$FB86`](kungfu.s#L11351) [C](kungfu.c#L19611)

## `$00F9` · `musicData`

- **Pointer** [`$FBAE`](kungfu.s#L11368) [C](kungfu.c#L19635) · [`$FBDA`](kungfu.s#L11394) [C](kungfu.c#L19693) · [`$FC2E`](kungfu.s#L11441) [C](kungfu.c#L19804) · [`$FC75`](kungfu.s#L11478) [C](kungfu.c#L19891) · [`$FC93`](kungfu.s#L11494) [C](kungfu.c#L19926) · [`$FCBC`](kungfu.s#L11514) [C](kungfu.c#L19971)
- **Write** [`$FB7C`](kungfu.s#L11347) [C](kungfu.c#L19607)

## `$00FB` · `musicQueue`

- **Read** [`$FB3C`](kungfu.s#L11308) [C](kungfu.c#L19527)
- **Write** [`$86F5`](kungfu.s#L1403) [C](kungfu.c#L2354) · [`$875C`](kungfu.s#L1461) [C](kungfu.c#L2455) · [`$8899`](kungfu.s#L1618) [C](kungfu.c#L2865) · [`$890C`](kungfu.s#L1690) [C](kungfu.c#L3005) · [`$8BE2`](kungfu.s#L2123) [C](kungfu.c#L3809) · [`$8DC4`](kungfu.s#L2370) [C](kungfu.c#L4258) · [`$C73E`](kungfu.s#L8080) [C](kungfu.c#L13803) · [`$F84F`](kungfu.s#L10904) [C](kungfu.c#L18813)

## `$00FC` · `noiseSfxQueue`

- **Read** [`$F9D9`](kungfu.s#L11139) [C](kungfu.c#L19221)
- **Read, modify and write** [`$F9E0`](kungfu.s#L11143) [C](kungfu.c#L19229) · [`$F9E4`](kungfu.s#L11145) [C](kungfu.c#L19235) · [`$F9E8`](kungfu.s#L11147) [C](kungfu.c#L19241) · [`$F9EC`](kungfu.s#L11149) [C](kungfu.c#L19247)
- **Write** [`$8769`](kungfu.s#L1469) [C](kungfu.c#L2470) · [`$8B9A`](kungfu.s#L2080) [C](kungfu.c#L3727) · [`$8BBB`](kungfu.s#L2101) [C](kungfu.c#L3769) · [`$BED9`](kungfu.s#L6845) [C](kungfu.c#L11486) · [`$C304`](kungfu.s#L7457) [C](kungfu.c#L12655) · [`$C3AC`](kungfu.s#L7562) [C](kungfu.c#L12873) · [`$C3C0`](kungfu.s#L7574) [C](kungfu.c#L12899) · [`$CAA8`](kungfu.s#L8543) [C](kungfu.c#L14653) · [`$CB9E`](kungfu.s#L8679) [C](kungfu.c#L14884) · [`$CDD0`](kungfu.s#L9003) [C](kungfu.c#L15447) · [`$D036`](kungfu.s#L9201) [C](kungfu.c#L15665) · [`$D3F4`](kungfu.s#L9751) [C](kungfu.c#L16700) · [`$D798`](kungfu.s#L10317) [C](kungfu.c#L17770) · [`$F84D`](kungfu.s#L10903) [C](kungfu.c#L18812)

## `$00FD` · `dmcSfxQueue`

- **Read** [`$C2A4`](kungfu.s#L7408) [C](kungfu.c#L12557) · [`$FAF6`](kungfu.s#L11269) [C](kungfu.c#L19448)
- **Write** [`$8864`](kungfu.s#L1587) [C](kungfu.c#L2806) · [`$899C`](kungfu.s#L1773) [C](kungfu.c#L3166) · [`$A5B5`](kungfu.s#L3368) [C](kungfu.c#L5307) · [`$A849`](kungfu.s#L3752) [C](kungfu.c#L6076) · [`$C2A8`](kungfu.s#L7410) [C](kungfu.c#L12559) · [`$C4BC`](kungfu.s#L7711) [C](kungfu.c#L13167) · [`$C4FA`](kungfu.s#L7743) [C](kungfu.c#L13234) · [`$F84B`](kungfu.s#L10902) [C](kungfu.c#L18811)

## `$00FE` · `sq2SfxQueue`

- **Read** [`$F967`](kungfu.s#L11087) [C](kungfu.c#L19141)
- **Read, modify and write** [`$F972`](kungfu.s#L11094) [C](kungfu.c#L19156) · [`$F976`](kungfu.s#L11096) [C](kungfu.c#L19162)
- **Write** [`$8B6D`](kungfu.s#L2050) [C](kungfu.c#L3669) · [`$8C04`](kungfu.s#L2144) [C](kungfu.c#L3854) · [`$A713`](kungfu.s#L3566) [C](kungfu.c#L5703) · [`$C4FD`](kungfu.s#L7745) [C](kungfu.c#L13236) · [`$CCFD`](kungfu.s#L8890) [C](kungfu.c#L15271) · [`$F849`](kungfu.s#L10901) [C](kungfu.c#L18810)

## `$00FF` · `sq1SfxQueue`

- **Read** [`$F8F0`](kungfu.s#L11013) [C](kungfu.c#L18995)
- **Read, modify and write** [`$F8F6`](kungfu.s#L11017) [C](kungfu.c#L19003) · [`$F8FA`](kungfu.s#L11019) [C](kungfu.c#L19009) · [`$F8FE`](kungfu.s#L11021) [C](kungfu.c#L19015)
- **Write** [`$B041`](kungfu.s#L4958) [C](kungfu.c#L8388) · [`$B06F`](kungfu.s#L4986) [C](kungfu.c#L8451) · [`$B17F`](kungfu.s#L5141) [C](kungfu.c#L8769) · [`$B1B6`](kungfu.s#L5176) [C](kungfu.c#L8832) · [`$B828`](kungfu.s#L6081) [C](kungfu.c#L10353) · [`$B832`](kungfu.s#L6086) [C](kungfu.c#L10364) · [`$B83C`](kungfu.s#L6091) [C](kungfu.c#L10375) · [`$C30D`](kungfu.s#L7466) [C](kungfu.c#L12674) · [`$C316`](kungfu.s#L7472) [C](kungfu.c#L12687) · [`$C31F`](kungfu.s#L7478) [C](kungfu.c#L12700) · [`$C39E`](kungfu.s#L7553) [C](kungfu.c#L12854) · [`$C3B6`](kungfu.s#L7568) [C](kungfu.c#L12886) · [`$C49F`](kungfu.s#L7695) [C](kungfu.c#L13129) · [`$C4A9`](kungfu.s#L7701) [C](kungfu.c#L13142) · [`$F847`](kungfu.s#L10900) [C](kungfu.c#L18809)

## `$0200` · `oamBuffer`

- **Write** [`$8453`](kungfu.s#L1021) [C](kungfu.c#L1691) · [`$845E`](kungfu.s#L1026) [C](kungfu.c#L1700) · [`$857F`](kungfu.s#L1202) [C](kungfu.c#L2033) · [`$896D`](kungfu.s#L1749) [C](kungfu.c#L3117) · [`$8A39`](kungfu.s#L1863) [C](kungfu.c#L3343) · [`$8A58`](kungfu.s#L1884) [C](kungfu.c#L3377) · [`$8A77`](kungfu.s#L1905) [C](kungfu.c#L3411) · [`$8A95`](kungfu.s#L1924) [C](kungfu.c#L3443) · [`$8DC8`](kungfu.s#L2372) [C](kungfu.c#L4260) · [`$8FAA`](kungfu.s#L2653) [C](kungfu.c#L4803)

## `$0300` · `ppuBufLen`

- **Read** [`$861F`](kungfu.s#L1284) [C](kungfu.c#L2146) · [`$BAF0`](kungfu.s#L6491) [C](kungfu.c#L11093) · [`$BB09`](kungfu.s#L6504) [C](kungfu.c#L11113) · [`$C772`](kungfu.s#L8108) [C](kungfu.c#L13857) · [`$C7CC`](kungfu.s#L8161) [C](kungfu.c#L13952) · [`$C7DD`](kungfu.s#L8170) [C](kungfu.c#L13968) · [`$C844`](kungfu.s#L8222) [C](kungfu.c#L14056) · [`$C84E`](kungfu.s#L8228) [C](kungfu.c#L14066) · [`$CBCF`](kungfu.s#L8714) [C](kungfu.c#L14952) · [`$CC3D`](kungfu.s#L8781) [C](kungfu.c#L15074) · [`$CC6B`](kungfu.s#L8805) [C](kungfu.c#L15108) · [`$CD32`](kungfu.s#L8922) [C](kungfu.c#L15318)
- **Write** [`$830F`](kungfu.s#L839) [C](kungfu.c#L1372) · [`$8655`](kungfu.s#L1308) [C](kungfu.c#L2177) · [`$888B`](kungfu.s#L1611) [C](kungfu.c#L2854) · [`$8F56`](kungfu.s#L2605) [C](kungfu.c#L4721) · [`$BB41`](kungfu.s#L6528) [C](kungfu.c#L11137) · [`$C79A`](kungfu.s#L8129) [C](kungfu.c#L13885) · [`$C854`](kungfu.s#L8231) [C](kungfu.c#L14069) · [`$CBD6`](kungfu.s#L8718) [C](kungfu.c#L14956) · [`$CBDD`](kungfu.s#L8721) [C](kungfu.c#L14959) · [`$CBE3`](kungfu.s#L8724) [C](kungfu.c#L14962) · [`$CBEC`](kungfu.s#L8729) [C](kungfu.c#L14970) · [`$CBF7`](kungfu.s#L8735) [C](kungfu.c#L14980) · [`$CBFB`](kungfu.s#L8737) [C](kungfu.c#L14982) · [`$CC44`](kungfu.s#L8784) [C](kungfu.c#L15077) · [`$CC4B`](kungfu.s#L8787) [C](kungfu.c#L15080) · [`$CC51`](kungfu.s#L8790) [C](kungfu.c#L15083) · [`$CC58`](kungfu.s#L8794) [C](kungfu.c#L15090) · [`$CC63`](kungfu.s#L8800) [C](kungfu.c#L15100) · [`$CC67`](kungfu.s#L8802) [C](kungfu.c#L15102) · [`$CC8D`](kungfu.s#L8824) [C](kungfu.c#L15134) · [`$CD56`](kungfu.s#L8939) [C](kungfu.c#L15335)

## `$0301` · `ppuBuffer`

- **Write** [`$8312`](kungfu.s#L840) [C](kungfu.c#L1373) · [`$8539`](kungfu.s#L1153) [C](kungfu.c#L1940) · [`$8624`](kungfu.s#L1286) [C](kungfu.c#L2148) · [`$86AD`](kungfu.s#L1365) [C](kungfu.c#L2290) · [`$86D0`](kungfu.s#L1384) [C](kungfu.c#L2327) · [`$8F59`](kungfu.s#L2606) [C](kungfu.c#L4722) · [`$BB12`](kungfu.s#L6509) [C](kungfu.c#L11118) · [`$C777`](kungfu.s#L8111) [C](kungfu.c#L13860) · [`$C77D`](kungfu.s#L8114) [C](kungfu.c#L13863) · [`$C783`](kungfu.s#L8117) [C](kungfu.c#L13866) · [`$C78C`](kungfu.s#L8122) [C](kungfu.c#L13874) · [`$C797`](kungfu.s#L8128) [C](kungfu.c#L13884) · [`$C7E2`](kungfu.s#L8172) [C](kungfu.c#L13970) · [`$C85A`](kungfu.s#L8234) [C](kungfu.c#L14072) · [`$CC70`](kungfu.s#L8808) [C](kungfu.c#L15111) · [`$CD37`](kungfu.s#L8924) [C](kungfu.c#L15320) · [`$CD3E`](kungfu.s#L8928) [C](kungfu.c#L15324) · [`$CD44`](kungfu.s#L8931) [C](kungfu.c#L15327) · [`$CD4D`](kungfu.s#L8935) [C](kungfu.c#L15331) · [`$CD53`](kungfu.s#L8938) [C](kungfu.c#L15334)

## `$035F` · `metaColumnX`

- **Write** [`$8ECA`](kungfu.s#L2517) [C](kungfu.c#L4557) · [`$8EFA`](kungfu.s#L2547) [C](kungfu.c#L4626)

## `$0366` · `paused`

- **Read** [`$8319`](kungfu.s#L843) [C](kungfu.c#L1376) · [`$872C`](kungfu.s#L1438) [C](kungfu.c#L2409) · [`$87A5`](kungfu.s#L1499) [C](kungfu.c#L2551) · [`$8807`](kungfu.s#L1543) [C](kungfu.c#L2674) · [`$88F4`](kungfu.s#L1674) [C](kungfu.c#L2970) · [`$8AA7`](kungfu.s#L1937) [C](kungfu.c#L3463) · [`$AC3F`](kungfu.s#L4362) [C](kungfu.c#L7219) · [`$C7B0`](kungfu.s#L8148) [C](kungfu.c#L13920)
- **Write** [`$88C5`](kungfu.s#L1648) [C](kungfu.c#L2915) · [`$88F9`](kungfu.s#L1676) [C](kungfu.c#L2972)

## `$0367` · `pauseDelay`

- **Read** [`$831C`](kungfu.s#L845) [C](kungfu.c#L1378) · [`$872F`](kungfu.s#L1439) [C](kungfu.c#L2410) · [`$87A8`](kungfu.s#L1500) [C](kungfu.c#L2552) · [`$880A`](kungfu.s#L1544) [C](kungfu.c#L2675) · [`$88DF`](kungfu.s#L1665) [C](kungfu.c#L2949) · [`$8AAA`](kungfu.s#L1939) [C](kungfu.c#L3465) · [`$AC42`](kungfu.s#L4363) [C](kungfu.c#L7220) · [`$C7B3`](kungfu.s#L8149) [C](kungfu.c#L13921)
- **Read, modify and write** [`$8902`](kungfu.s#L1681) [C](kungfu.c#L2984)
- **Write** [`$88C8`](kungfu.s#L1649) [C](kungfu.c#L2916) · [`$8910`](kungfu.s#L1692) [C](kungfu.c#L3007)

## `$0368` · `timeOver`

- **Read** [`$B26D`](kungfu.s#L5304) [C](kungfu.c#L9066) · [`$C7AB`](kungfu.s#L8145) [C](kungfu.c#L13913) · [`$CCD2`](kungfu.s#L8869) [C](kungfu.c#L15219)
- **Write** [`$C758`](kungfu.s#L8094) [C](kungfu.c#L13830)

## `$0369` · `startHeld`

- **Read** [`$8372`](kungfu.s#L895) [C](kungfu.c#L1483) · [`$88EA`](kungfu.s#L1670) [C](kungfu.c#L2962)
- **Write** [`$8381`](kungfu.s#L903) [C](kungfu.c#L1502) · [`$84BA`](kungfu.s#L1079) [C](kungfu.c#L1800) · [`$8759`](kungfu.s#L1460) [C](kungfu.c#L2454) · [`$88F1`](kungfu.s#L1673) [C](kungfu.c#L2969) · [`$8906`](kungfu.s#L1685) [C](kungfu.c#L2994)

## `$036A` · `lastUpButton`

- **Read** [`$A4E6`](kungfu.s#L3241) [C](kungfu.c#L5061)
- **Write** [`$A4ED`](kungfu.s#L3245) [C](kungfu.c#L5065)

## `$036B` · `attackLatch`

- **Read** [`$8E00`](kungfu.s#L2406) [C](kungfu.c#L4312) · [`$901D`](kungfu.s#L2719) [C](kungfu.c#L4905) · [`$A589`](kungfu.s#L3341) [C](kungfu.c#L5255) · [`$A591`](kungfu.s#L3345) [C](kungfu.c#L5263)
- **Write** [`$8E03`](kungfu.s#L2407) [C](kungfu.c#L4313) · [`$9020`](kungfu.s#L2720) [C](kungfu.c#L4906) · [`$A4E2`](kungfu.s#L3238) [C](kungfu.c#L5055) · [`$A582`](kungfu.s#L3336) [C](kungfu.c#L5247) · [`$A594`](kungfu.s#L3346) [C](kungfu.c#L5264)

## `$036D` · `curSlot`

- **Read** [`$AD0E`](kungfu.s#L4482) [C](kungfu.c#L7465) · [`$AE3F`](kungfu.s#L4662) [C](kungfu.c#L7833)
- **Write** [`$AD08`](kungfu.s#L4480) [C](kungfu.c#L7459)

## `$036E` · `lastPlayerPose`

- **Read** [`$87B8`](kungfu.s#L1509) [C](kungfu.c#L2568) · [`$8B06`](kungfu.s#L1993) [C](kungfu.c#L3574)
- **Write** [`$87C2`](kungfu.s#L1513) [C](kungfu.c#L2572) · [`$8B00`](kungfu.s#L1989) [C](kungfu.c#L3567) · [`$8B0B`](kungfu.s#L1995) [C](kungfu.c#L3576) · [`$A8F9`](kungfu.s#L3869) [C](kungfu.c#L6300)

## `$036F` · `lastPlayerAction`

- **Read** [`$87B5`](kungfu.s#L1508) [C](kungfu.c#L2567)
- **Write** [`$87BD`](kungfu.s#L1511) [C](kungfu.c#L2570) · [`$A8FC`](kungfu.s#L3870) [C](kungfu.c#L6301)

## `$0372` · `floorGoesRight`

- **Read** [`$8723`](kungfu.s#L1433) [C](kungfu.c#L2404) · [`$8B1F`](kungfu.s#L2007) [C](kungfu.c#L3605) · [`$8B46`](kungfu.s#L2028) [C](kungfu.c#L3632) · [`$8B50`](kungfu.s#L2035) [C](kungfu.c#L3642) · [`$A662`](kungfu.s#L3462) [C](kungfu.c#L5488) · [`$A6FB`](kungfu.s#L3555) [C](kungfu.c#L5684) · [`$A79B`](kungfu.s#L3649) [C](kungfu.c#L5874) · [`$A7E1`](kungfu.s#L3689) [C](kungfu.c#L5956) · [`$AA35`](kungfu.s#L4056) [C](kungfu.c#L6643) · [`$BABA`](kungfu.s#L6456) [C](kungfu.c#L11024) · [`$BE1C`](kungfu.s#L6739) [C](kungfu.c#L11280)
- **Write** [`$85AD`](kungfu.s#L1226) [C](kungfu.c#L2065)

## `$0373` · `grabbers`

- **Read** [`$A4B6`](kungfu.s#L3211) [C](kungfu.c#L5001) · [`$A4F3`](kungfu.s#L3248) [C](kungfu.c#L5072) · [`$A576`](kungfu.s#L3331) [C](kungfu.c#L5238) · [`$A5C0`](kungfu.s#L3374) [C](kungfu.c#L5315) · [`$A60A`](kungfu.s#L3413) [C](kungfu.c#L5397) · [`$A637`](kungfu.s#L3434) [C](kungfu.c#L5433) · [`$A76F`](kungfu.s#L3624) [C](kungfu.c#L5829) · [`$AE2D`](kungfu.s#L4653) [C](kungfu.c#L7824)
- **Read, modify and write** [`$A60F`](kungfu.s#L3415) [C](kungfu.c#L5403)
- **Write** [`$AE35`](kungfu.s#L4657) [C](kungfu.c#L7828)

## `$0375` · `grabberSlots`

- **Read** [`$A612`](kungfu.s#L3416) [C](kungfu.c#L5404) · [`$A63C`](kungfu.s#L3436) [C](kungfu.c#L5439) · [`$AE38`](kungfu.s#L4658) [C](kungfu.c#L7829)
- **Read, modify and write** [`$A617`](kungfu.s#L3418) [C](kungfu.c#L5406) · [`$A61A`](kungfu.s#L3419) [C](kungfu.c#L5407)
- **Write** [`$AE42`](kungfu.s#L4663) [C](kungfu.c#L7834)

## `$0377` · `grabTimer`

- **Read** [`$A5EE`](kungfu.s#L3395) [C](kungfu.c#L5358)
- **Read, modify and write** [`$A5CB`](kungfu.s#L3380) [C](kungfu.c#L5327)
- **Write** [`$A64F`](kungfu.s#L3448) [C](kungfu.c#L5461)

## `$0378` · `shakeOffCount`

- **Read** [`$A5E5`](kungfu.s#L3391) [C](kungfu.c#L5350)
- **Read, modify and write** [`$A5E2`](kungfu.s#L3390) [C](kungfu.c#L5349)
- **Write** [`$A652`](kungfu.s#L3450) [C](kungfu.c#L5466)

## `$0379` · `attackKind`

- **Read** [`$C280`](kungfu.s#L7389) [C](kungfu.c#L12515) · [`$C2CB`](kungfu.s#L7429) [C](kungfu.c#L12599) · [`$C32B`](kungfu.s#L7488) [C](kungfu.c#L12716) · [`$C55D`](kungfu.s#L7800) [C](kungfu.c#L13319) · [`$C57A`](kungfu.s#L7815) [C](kungfu.c#L13342) · [`$D0F0`](kungfu.s#L9304) [C](kungfu.c#L15882)
- **Write** [`$C678`](kungfu.s#L7964) [C](kungfu.c#L13598) · [`$CABE`](kungfu.s#L8555) [C](kungfu.c#L14676)

## `$037A` · `hitDamage`

- **Read** [`$C473`](kungfu.s#L7674) [C](kungfu.c#L13086) · [`$C931`](kungfu.s#L8351) [C](kungfu.c#L14279) · [`$CCAA`](kungfu.s#L8843) [C](kungfu.c#L15166)
- **Write** [`$A78E`](kungfu.s#L3640) [C](kungfu.c#L5856) · [`$BFEE`](kungfu.s#L7006) [C](kungfu.c#L11820) · [`$C332`](kungfu.s#L7491) [C](kungfu.c#L12719) · [`$C3CE`](kungfu.s#L7584) [C](kungfu.c#L12919) · [`$C543`](kungfu.s#L7785) [C](kungfu.c#L13297) · [`$C934`](kungfu.s#L8353) [C](kungfu.c#L14281) · [`$C97F`](kungfu.s#L8391) [C](kungfu.c#L14370) · [`$CAE3`](kungfu.s#L8576) [C](kungfu.c#L14717) · [`$CB76`](kungfu.s#L8661) [C](kungfu.c#L14858) · [`$CCA3`](kungfu.s#L8840) [C](kungfu.c#L15163) · [`$CDAE`](kungfu.s#L8988) [C](kungfu.c#L15428)

## `$037B` · `floorGoesRightCopy`

- **Write** [`$85B0`](kungfu.s#L1227) [C](kungfu.c#L2066)

## `$037C` · `liveEnemies`

- **Read** [`$A685`](kungfu.s#L3481) [C](kungfu.c#L5534) · [`$A976`](kungfu.s#L3944) [C](kungfu.c#L6431)
- **Read, modify and write** [`$AA76`](kungfu.s#L4090) [C](kungfu.c#L6723) · [`$B27C`](kungfu.s#L5313) [C](kungfu.c#L9086)

## `$037D` · `drawIndex`

- **Read** [`$B33D`](kungfu.s#L5421) [C](kungfu.c#L9271) · [`$B34B`](kungfu.s#L5429) [C](kungfu.c#L9285)
- **Write** [`$B2CA`](kungfu.s#L5355) [C](kungfu.c#L9151)

## `$037E` · `throwerTimer`

- **Read, modify and write** [`$AAF9`](kungfu.s#L4169) [C](kungfu.c#L6865)
- **Write** [`$8711`](kungfu.s#L1421) [C](kungfu.c#L2382) · [`$AB2E`](kungfu.s#L4199) [C](kungfu.c#L6917)

## `$0380` · `throwerSides`

- **Read** [`$AA23`](kungfu.s#L4047) [C](kungfu.c#L6623) · [`$AB25`](kungfu.s#L4196) [C](kungfu.c#L6914) · [`$B289`](kungfu.s#L5320) [C](kungfu.c#L9097)
- **Write** [`$AB28`](kungfu.s#L4197) [C](kungfu.c#L6915) · [`$B28F`](kungfu.s#L5322) [C](kungfu.c#L9099)

## `$0381` · `throwsPerTurn`

- **Read** [`$BEF0`](kungfu.s#L6860) [C](kungfu.c#L11507)
- **Write** [`$BDCF`](kungfu.s#L6694) [C](kungfu.c#L11186)

## `$0382` · `throwerTurnDelay`

- **Read** [`$BEF5`](kungfu.s#L6862) [C](kungfu.c#L11513) · [`$BF57`](kungfu.s#L6918) [C](kungfu.c#L11622)
- **Write** [`$BDC9`](kungfu.s#L6692) [C](kungfu.c#L11184)

## `$0383` · `lowThrowChance`

- **Read** [`$BE7F`](kungfu.s#L6796) [C](kungfu.c#L11398)
- **Write** [`$BDE7`](kungfu.s#L6708) [C](kungfu.c#L11217)

## `$0384` · `plaqueColumn`

- **Read** [`$BB18`](kungfu.s#L6511) [C](kungfu.c#L11120)
- **Write** [`$85E7`](kungfu.s#L1251) [C](kungfu.c#L2090)

## `$0385` · `plaqueDrawn`

- **Read** [`$BAB5`](kungfu.s#L6454) [C](kungfu.c#L11018)
- **Write** [`$BAB1`](kungfu.s#L6450) [C](kungfu.c#L11008) · [`$BB44`](kungfu.s#L6529) [C](kungfu.c#L11138)

## `$0386` · `multiHitCount`

- **Read** [`$C2B2`](kungfu.s#L7416) [C](kungfu.c#L12575)
- **Read, modify and write** [`$C2AF`](kungfu.s#L7414) [C](kungfu.c#L12570)
- **Write** [`$C21D`](kungfu.s#L7336) [C](kungfu.c#L12381)

## `$0387` · `spawnSlot`

- **Read** [`$AA28`](kungfu.s#L4049) [C](kungfu.c#L6629) · [`$AAFE`](kungfu.s#L4171) [C](kungfu.c#L6871) · [`$AB31`](kungfu.s#L4200) [C](kungfu.c#L6918)
- **Write** [`$AA73`](kungfu.s#L4089) [C](kungfu.c#L6722)

## `$0388` · `playerLost`

- **Read** [`$8852`](kungfu.s#L1578) [C](kungfu.c#L2785) · [`$C834`](kungfu.s#L8214) [C](kungfu.c#L14033)
- **Write** [`$B264`](kungfu.s#L5300) [C](kungfu.c#L9062)

## `$038A` · `walkPoseTime`

- **Read** [`$D4EB`](kungfu.s#L9915) [C](kungfu.c#L17012)
- **Write** [`$8597`](kungfu.s#L1215) [C](kungfu.c#L2050) · [`$8B26`](kungfu.s#L2011) [C](kungfu.c#L3609) · [`$D35D`](kungfu.s#L9658) [C](kungfu.c#L16538)

## `$038B` · `walkSpeedFrac`

- **Read** [`$D4FA`](kungfu.s#L9923) [C](kungfu.c#L17023)
- **Write** [`$859C`](kungfu.s#L1217) [C](kungfu.c#L2052) · [`$8B2B`](kungfu.s#L2013) [C](kungfu.c#L3611) · [`$D360`](kungfu.s#L9659) [C](kungfu.c#L16539)

## `$038C` · `boss5Alert`

- **Read** [`$C25E`](kungfu.s#L7370) [C](kungfu.c#L12466) · [`$D33A`](kungfu.s#L9637) [C](kungfu.c#L16505) · [`$D38A`](kungfu.s#L9686) [C](kungfu.c#L16592)
- **Write** [`$C26C`](kungfu.s#L7379) [C](kungfu.c#L12486) · [`$D43D`](kungfu.s#L9802) [C](kungfu.c#L16795)

## `$038D` · `playerKnockedOut`

- **Read** [`$A900`](kungfu.s#L3873) [C](kungfu.c#L6307)
- **Write** [`$C534`](kungfu.s#L7776) [C](kungfu.c#L13281)

## `$038F` · `playerFrameChanged`

- **Read** [`$87D8`](kungfu.s#L1524) [C](kungfu.c#L2601) · [`$883D`](kungfu.s#L1567) [C](kungfu.c#L2754) · [`$8E5C`](kungfu.s#L2453) [C](kungfu.c#L4429) · [`$A960`](kungfu.s#L3932) [C](kungfu.c#L6412)
- **Write** [`$876F`](kungfu.s#L1473) [C](kungfu.c#L2477) · [`$87CF`](kungfu.s#L1520) [C](kungfu.c#L2586) · [`$8B1B`](kungfu.s#L2004) [C](kungfu.c#L3599) · [`$A932`](kungfu.s#L3901) [C](kungfu.c#L6339) · [`$C531`](kungfu.s#L7775) [C](kungfu.c#L13280)

## `$0390` · `floorTime`

- **Read** [`$C72A`](kungfu.s#L8071) [C](kungfu.c#L13782) · [`$C789`](kungfu.s#L8121) [C](kungfu.c#L13873)
- **Read, modify and write** [`$C74A`](kungfu.s#L8087) [C](kungfu.c#L13816)
- **Write** [`$85C3`](kungfu.s#L1237) [C](kungfu.c#L2076) · [`$C75F`](kungfu.s#L8098) [C](kungfu.c#L13837)

## `$0394` · `hopUnused`

- **Write** [`$C9EF`](kungfu.s#L8445) [C](kungfu.c#L14473)

## `$0398` · `boss4PieceX`

- **Read** [`$D8A2`](kungfu.s#L10468) [C](kungfu.c#L18059) · [`$D8AB`](kungfu.s#L10474) [C](kungfu.c#L18072) · [`$D8D8`](kungfu.s#L10493) [C](kungfu.c#L18095)
- **Write** [`$D84C`](kungfu.s#L10418) [C](kungfu.c#L17960) · [`$D8AE`](kungfu.s#L10475) [C](kungfu.c#L18073)

## `$0399` · `boss4PieceY`

- **Read** [`$D8B8`](kungfu.s#L10479) [C](kungfu.c#L18077) · [`$D8C4`](kungfu.s#L10484) [C](kungfu.c#L18086)
- **Write** [`$D854`](kungfu.s#L10422) [C](kungfu.c#L17964) · [`$D8BB`](kungfu.s#L10480) [C](kungfu.c#L18078)

## `$039A` · `bossHitAgain`

- **Read** [`$D04A`](kungfu.s#L9216) [C](kungfu.c#L15696) · [`$D13C`](kungfu.s#L9345) [C](kungfu.c#L15973) · [`$D8B1`](kungfu.s#L10476) [C](kungfu.c#L18074)
- **Read, modify and write** [`$D8E1`](kungfu.s#L10497) [C](kungfu.c#L18099)
- **Write** [`$D051`](kungfu.s#L9219) [C](kungfu.c#L15703) · [`$D070`](kungfu.s#L9234) [C](kungfu.c#L15732) · [`$D14C`](kungfu.s#L9355) [C](kungfu.c#L15990) · [`$D85F`](kungfu.s#L10427) [C](kungfu.c#L17969) · [`$D8E8`](kungfu.s#L10500) [C](kungfu.c#L18106)

## `$039B` · `boss4DoubleOn`

- **Read** [`$A688`](kungfu.s#L3482) [C](kungfu.c#L5535) · [`$A9AA`](kungfu.s#L3973) [C](kungfu.c#L6492) · [`$C4CE`](kungfu.s#L7721) [C](kungfu.c#L13188) · [`$D1D6`](kungfu.s#L9432) [C](kungfu.c#L16155) · [`$D246`](kungfu.s#L9494) [C](kungfu.c#L16259)
- **Write** [`$C4D7`](kungfu.s#L7725) [C](kungfu.c#L13196) · [`$D1E7`](kungfu.s#L9439) [C](kungfu.c#L16174) · [`$DA06`](kungfu.s#L10670) [C](kungfu.c#L18429)

## `$039C` · `boss4DoubleSlot`

- **Read** [`$C4DA`](kungfu.s#L7726) [C](kungfu.c#L13197) · [`$D209`](kungfu.s#L9455) [C](kungfu.c#L16190) · [`$D231`](kungfu.s#L9480) [C](kungfu.c#L16235) · [`$D243`](kungfu.s#L9493) [C](kungfu.c#L16258) · [`$D9A2`](kungfu.s#L10617) [C](kungfu.c#L18336) · [`$D9AE`](kungfu.s#L10622) [C](kungfu.c#L18349) · [`$D9BF`](kungfu.s#L10631) [C](kungfu.c#L18365) · [`$D9E7`](kungfu.s#L10655) [C](kungfu.c#L18395) · [`$D9FC`](kungfu.s#L10666) [C](kungfu.c#L18421)
- **Write** [`$D1E0`](kungfu.s#L9436) [C](kungfu.c#L16171)

## `$039D` · `boss4InRange`

- **Read** [`$D1CB`](kungfu.s#L9427) [C](kungfu.c#L16142)
- **Write** [`$D125`](kungfu.s#L9334) [C](kungfu.c#L15950) · [`$DA1F`](kungfu.s#L10683) [C](kungfu.c#L18452) · [`$DA39`](kungfu.s#L10699) [C](kungfu.c#L18481) · [`$DA3F`](kungfu.s#L10703) [C](kungfu.c#L18488)

## `$039E` · `boss4DoubleCastStep`

- **Read** [`$D273`](kungfu.s#L9520) [C](kungfu.c#L16306) · [`$D282`](kungfu.s#L9527) [C](kungfu.c#L16320)
- **Read, modify and write** [`$D27D`](kungfu.s#L9524) [C](kungfu.c#L16314)
- **Write** [`$D270`](kungfu.s#L9518) [C](kungfu.c#L16301)

## `$039F` · `boss4DoubleDist`

- **Read** [`$D2A7`](kungfu.s#L9548) [C](kungfu.c#L16358) · [`$D2B0`](kungfu.s#L9552) [C](kungfu.c#L16366)
- **Write** [`$D206`](kungfu.s#L9454) [C](kungfu.c#L16189)

## `$03A0` · `endingStep`

- **Read** [`$8CC8`](kungfu.s#L2235) [C](kungfu.c#L4020) · [`$8CEC`](kungfu.s#L2253) [C](kungfu.c#L4051)
- **Read, modify and write** [`$8CC5`](kungfu.s#L2234) [C](kungfu.c#L4019)
- **Write** [`$8CD3`](kungfu.s#L2240) [C](kungfu.c#L4029)

## `$03A1` · `endingAnim`

- **Read** [`$8D1C`](kungfu.s#L2279) [C](kungfu.c#L4098) · [`$8D28`](kungfu.s#L2285) [C](kungfu.c#L4111) · [`$8D69`](kungfu.s#L2318) [C](kungfu.c#L4169)
- **Read, modify and write** [`$8D19`](kungfu.s#L2278) [C](kungfu.c#L4097)
- **Write** [`$8CD6`](kungfu.s#L2241) [C](kungfu.c#L4030) · [`$8D25`](kungfu.s#L2283) [C](kungfu.c#L4106) · [`$8D7D`](kungfu.s#L2329) [C](kungfu.c#L4191)

## `$03A2` · `popupTimer`

- **Read** [`$C603`](kungfu.s#L7898) [C](kungfu.c#L13483)
- **Read, modify and write** [`$C608`](kungfu.s#L7900) [C](kungfu.c#L13489)
- **Write** [`$C5F9`](kungfu.s#L7889) [C](kungfu.c#L13465)

## `$03AA` · `throwerDelay`

- **Read** [`$AB2B`](kungfu.s#L4198) [C](kungfu.c#L6916)
- **Write** [`$870E`](kungfu.s#L1420) [C](kungfu.c#L2381)

## `$03AB` · `timerFrac`

- **Read** [`$C702`](kungfu.s#L8049) [C](kungfu.c#L13739)
- **Write** [`$C708`](kungfu.s#L8052) [C](kungfu.c#L13742) · [`$C712`](kungfu.s#L8057) [C](kungfu.c#L13751)

## `$03AC` · `shakeLastInput`

- **Read** [`$A5D0`](kungfu.s#L3382) [C](kungfu.c#L5333)
- **Write** [`$A5D9`](kungfu.s#L3386) [C](kungfu.c#L5337)

## `$03AD` · `knifeFracX`

- **Read** [`$C06A`](kungfu.s#L7073) [C](kungfu.c#L11938)
- **Write** [`$C015`](kungfu.s#L7024) [C](kungfu.c#L11849) · [`$C071`](kungfu.s#L7076) [C](kungfu.c#L11941)

## `$03B1` · `killCount`

- **Read** [`$C56E`](kungfu.s#L7809) [C](kungfu.c#L13332)
- **Read, modify and write** [`$C54D`](kungfu.s#L7793) [C](kungfu.c#L13312)
- **Write** [`$C577`](kungfu.s#L7814) [C](kungfu.c#L13341)

## `$03B2` · `bigHealthBonus`

- **Read** [`$CCB2`](kungfu.s#L8846) [C](kungfu.c#L15173)
- **Write** [`$A7E6`](kungfu.s#L3691) [C](kungfu.c#L5962)

## `$03C2` · `drawOrder`

- **Read** [`$B2CD`](kungfu.s#L5357) [C](kungfu.c#L9153) · [`$B340`](kungfu.s#L5423) [C](kungfu.c#L9273) · [`$B9B8`](kungfu.s#L6305) [C](kungfu.c#L10757) · [`$B9C4`](kungfu.s#L6310) [C](kungfu.c#L10766)
- **Write** [`$8516`](kungfu.s#L1132) [C](kungfu.c#L1902) · [`$B2BC`](kungfu.s#L5346) [C](kungfu.c#L9136) · [`$B9A7`](kungfu.s#L6295) [C](kungfu.c#L10737) · [`$B9CB`](kungfu.s#L6313) [C](kungfu.c#L10769)

## `$03C9` · `sparkAttr`

- **Read** [`$C1E3`](kungfu.s#L7296) [C](kungfu.c#L12307)
- **Write** [`$C00A`](kungfu.s#L7017) [C](kungfu.c#L11839) · [`$C2DE`](kungfu.s#L7436) [C](kungfu.c#L12610) · [`$C3EA`](kungfu.s#L7597) [C](kungfu.c#L12936) · [`$C8FE`](kungfu.s#L8326) [C](kungfu.c#L14231) · [`$C9AB`](kungfu.s#L8409) [C](kungfu.c#L14400) · [`$CB08`](kungfu.s#L8593) [C](kungfu.c#L14738) · [`$CB99`](kungfu.s#L8677) [C](kungfu.c#L14882) · [`$CDCD`](kungfu.s#L9002) [C](kungfu.c#L15446)

## `$03CD` · `demoInputIndex`

- **Read** [`$8DE5`](kungfu.s#L2393) [C](kungfu.c#L4292)
- **Read, modify and write** [`$8DEE`](kungfu.s#L2398) [C](kungfu.c#L4301)
- **Write** [`$84D1`](kungfu.s#L1090) [C](kungfu.c#L1818)

## `$03CF` · `floor4EventsOn`

- **Read** [`$AD1F`](kungfu.s#L4491) [C](kungfu.c#L7486)
- **Write** [`$AC32`](kungfu.s#L4355) [C](kungfu.c#L7207) · [`$AC3A`](kungfu.s#L4359) [C](kungfu.c#L7213)

## `$03D0` · `knifeY`

- **Read** [`$BFCB`](kungfu.s#L6987) [C](kungfu.c#L11768) · [`$BFFA`](kungfu.s#L7011) [C](kungfu.c#L11829) · [`$C03D`](kungfu.s#L7049) [C](kungfu.c#L11900)
- **Write** [`$BECF`](kungfu.s#L6841) [C](kungfu.c#L11482)

## `$03D4` · `knifeX`

- **Read** [`$BFC6`](kungfu.s#L6985) [C](kungfu.c#L11766) · [`$BFDB`](kungfu.s#L6993) [C](kungfu.c#L11790) · [`$BFFF`](kungfu.s#L7013) [C](kungfu.c#L11831) · [`$C051`](kungfu.s#L7058) [C](kungfu.c#L11909) · [`$C08A`](kungfu.s#L7091) [C](kungfu.c#L11970)
- **Write** [`$BEC3`](kungfu.s#L6835) [C](kungfu.c#L11476) · [`$C090`](kungfu.s#L7094) [C](kungfu.c#L11973)

## `$03D8` · `sparkState`

- **Read** [`$C1BB`](kungfu.s#L7276) [C](kungfu.c#L12269) · [`$C1FB`](kungfu.s#L7313) [C](kungfu.c#L12337)
- **Read, modify and write** [`$C1C8`](kungfu.s#L7282) [C](kungfu.c#L12283)
- **Write** [`$C030`](kungfu.s#L7040) [C](kungfu.c#L11881) · [`$C1CF`](kungfu.s#L7286) [C](kungfu.c#L12294) · [`$C916`](kungfu.s#L8336) [C](kungfu.c#L14257) · [`$C9A5`](kungfu.s#L8407) [C](kungfu.c#L14398)

## `$03DC` · `sparkY`

- **Read** [`$C1D6`](kungfu.s#L7290) [C](kungfu.c#L12301)
- **Write** [`$C026`](kungfu.s#L7036) [C](kungfu.c#L11877) · [`$C8D3`](kungfu.s#L8304) [C](kungfu.c#L14202) · [`$C99A`](kungfu.s#L8403) [C](kungfu.c#L14394)

## `$03E0` · `sparkX`

- **Read** [`$C1EA`](kungfu.s#L7299) [C](kungfu.c#L12310)
- **Write** [`$C02B`](kungfu.s#L7038) [C](kungfu.c#L11879) · [`$C8F9`](kungfu.s#L8324) [C](kungfu.c#L14229) · [`$C9A0`](kungfu.s#L8405) [C](kungfu.c#L14396)

## `$03E4` · `throwerHold`

- **Read** [`$BF1C`](kungfu.s#L6884) [C](kungfu.c#L11541)
- **Write** [`$BE01`](kungfu.s#L6725) [C](kungfu.c#L11247) · [`$BE30`](kungfu.s#L6749) [C](kungfu.c#L11301) · [`$BE48`](kungfu.s#L6763) [C](kungfu.c#L11327)

## `$03E8` · `knifeThrowStep`

- **Read** [`$BE98`](kungfu.s#L6811) [C](kungfu.c#L11435) · [`$BEC6`](kungfu.s#L6836) [C](kungfu.c#L11477)
- **Read, modify and write** [`$BE9C`](kungfu.s#L6813) [C](kungfu.c#L11437)
- **Write** [`$BE87`](kungfu.s#L6802) [C](kungfu.c#L11411) · [`$BED4`](kungfu.s#L6843) [C](kungfu.c#L11484) · [`$BF05`](kungfu.s#L6869) [C](kungfu.c#L11520) · [`$BF0D`](kungfu.s#L6874) [C](kungfu.c#L11528)

## `$03EC` · `knifeState`

- **Read** [`$BE64`](kungfu.s#L6781) [C](kungfu.c#L11370) · [`$BFB4`](kungfu.s#L6976) [C](kungfu.c#L11746) · [`$C036`](kungfu.s#L7046) [C](kungfu.c#L11893) · [`$C078`](kungfu.s#L7080) [C](kungfu.c#L11952)
- **Write** [`$BEB2`](kungfu.s#L6825) [C](kungfu.c#L11460) · [`$BEBB`](kungfu.s#L6830) [C](kungfu.c#L11468) · [`$C012`](kungfu.s#L7023) [C](kungfu.c#L11848)

## `$03F0` · `knifeThrowCount`

- **Read** [`$BEED`](kungfu.s#L6859) [C](kungfu.c#L11506) · [`$BF2A`](kungfu.s#L6890) [C](kungfu.c#L11559) · [`$BF68`](kungfu.s#L6930) [C](kungfu.c#L11645) · [`$BF7E`](kungfu.s#L6942) [C](kungfu.c#L11675)
- **Read, modify and write** [`$BEEA`](kungfu.s#L6858) [C](kungfu.c#L11505)
- **Write** [`$BF02`](kungfu.s#L6868) [C](kungfu.c#L11519)

## `$03F4` · `throwerTurnedBack`

- **Read** [`$BF71`](kungfu.s#L6934) [C](kungfu.c#L11657)
- **Write** [`$BF33`](kungfu.s#L6894) [C](kungfu.c#L11567) · [`$BF87`](kungfu.s#L6946) [C](kungfu.c#L11683)

## `$03F8` · `boomerangState`

- **Read** [`$C93F`](kungfu.s#L8362) [C](kungfu.c#L14299) · [`$C944`](kungfu.s#L8364) [C](kungfu.c#L14305) · [`$C96D`](kungfu.s#L8381) [C](kungfu.c#L14346) · [`$C9B1`](kungfu.s#L8412) [C](kungfu.c#L14403) · [`$D084`](kungfu.s#L9246) [C](kungfu.c#L15768) · [`$D616`](kungfu.s#L10109) [C](kungfu.c#L17361) · [`$D642`](kungfu.s#L10130) [C](kungfu.c#L17403) · [`$D67C`](kungfu.s#L10162) [C](kungfu.c#L17464) · [`$D689`](kungfu.s#L10170) [C](kungfu.c#L17483) · [`$D699`](kungfu.s#L10184) [C](kungfu.c#L17506) · [`$D7C5`](kungfu.s#L10341) [C](kungfu.c#L17811) · [`$D803`](kungfu.s#L10380) [C](kungfu.c#L17896)
- **Write** [`$D62D`](kungfu.s#L10120) [C](kungfu.c#L17383) · [`$D6A8`](kungfu.s#L10191) [C](kungfu.c#L17525) · [`$D6E8`](kungfu.s#L10226) [C](kungfu.c#L17590) · [`$D728`](kungfu.s#L10258) [C](kungfu.c#L17647) · [`$D765`](kungfu.s#L10290) [C](kungfu.c#L17716) · [`$D778`](kungfu.s#L10299) [C](kungfu.c#L17732)

## `$03FA` · `boomerangFracX`

- **Read** [`$D7B1`](kungfu.s#L10330) [C](kungfu.c#L17793)
- **Write** [`$D7B7`](kungfu.s#L10333) [C](kungfu.c#L17796)

## `$03FC` · `burstWobble`

- **Read** [`$B0A7`](kungfu.s#L5013) [C](kungfu.c#L8498) · [`$B0E8`](kungfu.s#L5050) [C](kungfu.c#L8572)
- **Read, modify and write** [`$B0FA`](kungfu.s#L5060) [C](kungfu.c#L8593)
- **Write** [`$B0AE`](kungfu.s#L5016) [C](kungfu.c#L8505) · [`$B0FF`](kungfu.s#L5062) [C](kungfu.c#L8599)

## `$0400` · `boomerangX`

- **Read** [`$C95B`](kungfu.s#L8374) [C](kungfu.c#L14327) · [`$C99D`](kungfu.s#L8404) [C](kungfu.c#L14395) · [`$D75A`](kungfu.s#L10284) [C](kungfu.c#L17703) · [`$D7EE`](kungfu.s#L10366) [C](kungfu.c#L17865) · [`$D833`](kungfu.s#L10402) [C](kungfu.c#L17930)
- **Write** [`$D6B0`](kungfu.s#L10196) [C](kungfu.c#L17530) · [`$D76A`](kungfu.s#L10292) [C](kungfu.c#L17718) · [`$D7F1`](kungfu.s#L10367) [C](kungfu.c#L17866)

## `$0402` · `boomerangXHi`

- **Read** [`$C954`](kungfu.s#L8371) [C](kungfu.c#L14320) · [`$D742`](kungfu.s#L10271) [C](kungfu.c#L17679) · [`$D749`](kungfu.s#L10275) [C](kungfu.c#L17686) · [`$D78B`](kungfu.s#L10310) [C](kungfu.c#L17756) · [`$D7FC`](kungfu.s#L10377) [C](kungfu.c#L17889)
- **Read, modify and write** [`$D7EA`](kungfu.s#L10363) [C](kungfu.c#L17859) · [`$D7F6`](kungfu.s#L10369) [C](kungfu.c#L17872)
- **Write** [`$D6BD`](kungfu.s#L10201) [C](kungfu.c#L17535) · [`$D76D`](kungfu.s#L10293) [C](kungfu.c#L17719)

## `$0404` · `boomerangY`

- **Read** [`$C960`](kungfu.s#L8376) [C](kungfu.c#L14329) · [`$C997`](kungfu.s#L8402) [C](kungfu.c#L14393) · [`$D70E`](kungfu.s#L10246) [C](kungfu.c#L17628) · [`$D820`](kungfu.s#L10393) [C](kungfu.c#L17921)
- **Write** [`$D6D2`](kungfu.s#L10213) [C](kungfu.c#L17561) · [`$D714`](kungfu.s#L10249) [C](kungfu.c#L17631)

## `$0406` · `boomerangKind`

- **Read** [`$D68D`](kungfu.s#L10173) [C](kungfu.c#L17486) · [`$D6C2`](kungfu.s#L10203) [C](kungfu.c#L17537) · [`$D6F7`](kungfu.s#L10232) [C](kungfu.c#L17600)
- **Write** [`$D621`](kungfu.s#L10114) [C](kungfu.c#L17374) · [`$D77E`](kungfu.s#L10301) [C](kungfu.c#L17734)

## `$0408` · `boomerangSpeed`

- **Read** [`$D6DB`](kungfu.s#L10218) [C](kungfu.c#L17573) · [`$D7BF`](kungfu.s#L10339) [C](kungfu.c#L17809)
- **Write** [`$D6B5`](kungfu.s#L10198) [C](kungfu.c#L17532) · [`$D72D`](kungfu.s#L10260) [C](kungfu.c#L17649) · [`$D7C2`](kungfu.s#L10340) [C](kungfu.c#L17810)

## `$040A` · `boomerangFrame`

- **Read** [`$D7A7`](kungfu.s#L10325) [C](kungfu.c#L17785) · [`$D810`](kungfu.s#L10386) [C](kungfu.c#L17914)
- **Read, modify and write** [`$D7A4`](kungfu.s#L10324) [C](kungfu.c#L17784)
- **Write** [`$D6B8`](kungfu.s#L10199) [C](kungfu.c#L17533) · [`$D7AC`](kungfu.s#L10327) [C](kungfu.c#L17787)

## `$040C` · `boomerangArcStep`

- **Read** [`$D6EE`](kungfu.s#L10228) [C](kungfu.c#L17596) · [`$D71A`](kungfu.s#L10251) [C](kungfu.c#L17633) · [`$D721`](kungfu.s#L10254) [C](kungfu.c#L17640) · [`$D7D0`](kungfu.s#L10346) [C](kungfu.c#L17824)
- **Read, modify and write** [`$D717`](kungfu.s#L10250) [C](kungfu.c#L17632)
- **Write** [`$D626`](kungfu.s#L10116) [C](kungfu.c#L17376)

## `$040E` · `boomerangLive`

- **Read** [`$C970`](kungfu.s#L8382) [C](kungfu.c#L14347)
- **Write** [`$C9B4`](kungfu.s#L8413) [C](kungfu.c#L14404) · [`$D630`](kungfu.s#L10121) [C](kungfu.c#L17384) · [`$D77B`](kungfu.s#L10300) [C](kungfu.c#L17733)

## `$0410` · `hopState`

- **Read** [`$ADF0`](kungfu.s#L4614) [C](kungfu.c#L7751) · [`$C9BB`](kungfu.s#L8419) [C](kungfu.c#L14420)
- **Write** [`$B2B6`](kungfu.s#L5340) [C](kungfu.c#L9124) · [`$C9E5`](kungfu.s#L8441) [C](kungfu.c#L14469) · [`$CA7A`](kungfu.s#L8518) [C](kungfu.c#L14613)

## `$0414` · `hopStep`

- **Read** [`$CA01`](kungfu.s#L8457) [C](kungfu.c#L14494) · [`$CA17`](kungfu.s#L8468) [C](kungfu.c#L14516) · [`$CA2A`](kungfu.s#L8477) [C](kungfu.c#L14536) · [`$CA4A`](kungfu.s#L8494) [C](kungfu.c#L14571) · [`$CA60`](kungfu.s#L8505) [C](kungfu.c#L14593) · [`$CAE9`](kungfu.s#L8579) [C](kungfu.c#L14720)
- **Write** [`$C9E9`](kungfu.s#L8443) [C](kungfu.c#L14471) · [`$CA04`](kungfu.s#L8458) [C](kungfu.c#L14495) · [`$CAEC`](kungfu.s#L8580) [C](kungfu.c#L14721)

## `$0418` · `hopStartY`

- **Read** [`$CB15`](kungfu.s#L8601) [C](kungfu.c#L14756) · [`$CB22`](kungfu.s#L8610) [C](kungfu.c#L14768) · [`$CB35`](kungfu.s#L8623) [C](kungfu.c#L14784) · [`$CB44`](kungfu.s#L8633) [C](kungfu.c#L14797)
- **Write** [`$C9F4`](kungfu.s#L8447) [C](kungfu.c#L14475)

## `$041C` · `hopRise`

- **Read** [`$CB1C`](kungfu.s#L8606) [C](kungfu.c#L14761) · [`$CB29`](kungfu.s#L8615) [C](kungfu.c#L14773) · [`$CB2F`](kungfu.s#L8619) [C](kungfu.c#L14780) · [`$CB3E`](kungfu.s#L8629) [C](kungfu.c#L14793)
- **Write** [`$C9EC`](kungfu.s#L8444) [C](kungfu.c#L14472) · [`$CA1A`](kungfu.s#L8469) [C](kungfu.c#L14517) · [`$CA30`](kungfu.s#L8480) [C](kungfu.c#L14539) · [`$CA50`](kungfu.s#L8497) [C](kungfu.c#L14574) · [`$CA66`](kungfu.s#L8508) [C](kungfu.c#L14596)

## `$0420` · `bossAttackWait`

- **Read** [`$D090`](kungfu.s#L9251) [C](kungfu.c#L15781) · [`$D15F`](kungfu.s#L9365) [C](kungfu.c#L16017)
- **Write** [`$D0B8`](kungfu.s#L9269) [C](kungfu.c#L15815) · [`$D0C6`](kungfu.s#L9278) [C](kungfu.c#L15827) · [`$D0D9`](kungfu.s#L9291) [C](kungfu.c#L15860) · [`$D176`](kungfu.s#L9377) [C](kungfu.c#L16052) · [`$D1A8`](kungfu.s#L9404) [C](kungfu.c#L16101) · [`$D21F`](kungfu.s#L9468) [C](kungfu.c#L16213)

## `$0421` · `fragmentY`

- **Read** [`$B7E3`](kungfu.s#L6044) [C](kungfu.c#L10273) · [`$B985`](kungfu.s#L6273) [C](kungfu.c#L10702) · [`$CB5F`](kungfu.s#L8649) [C](kungfu.c#L14824) · [`$CB82`](kungfu.s#L8666) [C](kungfu.c#L14867)
- **Write** [`$B08A`](kungfu.s#L5001) [C](kungfu.c#L8476) · [`$B7E6`](kungfu.s#L6045) [C](kungfu.c#L10274)

## `$0424` · `fragmentSpeedX`

- **Read** [`$B795`](kungfu.s#L5996) [C](kungfu.c#L10197) · [`$B7A1`](kungfu.s#L6004) [C](kungfu.c#L10205)
- **Write** [`$B095`](kungfu.s#L5005) [C](kungfu.c#L8480)

## `$0427` · `fragmentSpeedY`

- **Read** [`$B7C2`](kungfu.s#L6024) [C](kungfu.c#L10246) · [`$B7CE`](kungfu.s#L6032) [C](kungfu.c#L10254)
- **Write** [`$B09B`](kungfu.s#L5007) [C](kungfu.c#L8482)

## `$042A` · `fragmentFracX`

- **Read** [`$B7A9`](kungfu.s#L6009) [C](kungfu.c#L10210)
- **Write** [`$B7AC`](kungfu.s#L6010) [C](kungfu.c#L10211)

## `$042D` · `fragmentFracY`

- **Read** [`$B7D6`](kungfu.s#L6037) [C](kungfu.c#L10259)
- **Write** [`$B7D9`](kungfu.s#L6038) [C](kungfu.c#L10260)

## `$0430` · `fragmentActive`

- **Read** [`$B78B`](kungfu.s#L5992) [C](kungfu.c#L10181) · [`$B97E`](kungfu.s#L6270) [C](kungfu.c#L10695) · [`$CB56`](kungfu.s#L8645) [C](kungfu.c#L14816)
- **Write** [`$B08F`](kungfu.s#L5003) [C](kungfu.c#L8478) · [`$B7EF`](kungfu.s#L6050) [C](kungfu.c#L10282)

## `$0433` · `knifeAttr`

- **Read** [`$C04A`](kungfu.s#L7055) [C](kungfu.c#L11906)
- **Write** [`$BFC3`](kungfu.s#L6984) [C](kungfu.c#L11765)

## `$0437` · `effectTile`

- **Read** [`$B89B`](kungfu.s#L6152) [C](kungfu.c#L10496) · [`$B8CF`](kungfu.s#L6181) [C](kungfu.c#L10557) · [`$B905`](kungfu.s#L6212) [C](kungfu.c#L10616) · [`$B938`](kungfu.s#L6235) [C](kungfu.c#L10643)
- **Write** [`$B8AE`](kungfu.s#L6160) [C](kungfu.c#L10516) · [`$B8BA`](kungfu.s#L6165) [C](kungfu.c#L10525) · [`$B8C6`](kungfu.s#L6172) [C](kungfu.c#L10535) · [`$B8DA`](kungfu.s#L6188) [C](kungfu.c#L10575)

## `$043A` · `effectTimer`

- **Read** [`$B8A0`](kungfu.s#L6154) [C](kungfu.c#L10502) · [`$B8B1`](kungfu.s#L6161) [C](kungfu.c#L10517)
- **Read, modify and write** [`$B8A5`](kungfu.s#L6156) [C](kungfu.c#L10508)
- **Write** [`$B8DF`](kungfu.s#L6190) [C](kungfu.c#L10577)

## `$043D` · `effectY`

- **Read** [`$B920`](kungfu.s#L6225) [C](kungfu.c#L10633)
- **Write** [`$B8F9`](kungfu.s#L6203) [C](kungfu.c#L10597)

## `$0440` · `flyerPointWait`

- **Read** [`$AC47`](kungfu.s#L4365) [C](kungfu.c#L7226)
- **Read, modify and write** [`$AC4C`](kungfu.s#L4367) [C](kungfu.c#L7232)
- **Write** [`$AC72`](kungfu.s#L4387) [C](kungfu.c#L7281)

## `$0444` · `flyerMode`

- **Read** [`$AE8E`](kungfu.s#L4710) [C](kungfu.c#L7910) · [`$AEFA`](kungfu.s#L4774) [C](kungfu.c#L8016) · [`$AF06`](kungfu.s#L4780) [C](kungfu.c#L8029) · [`$AF5F`](kungfu.s#L4827) [C](kungfu.c#L8118) · [`$AFCD`](kungfu.s#L4894) [C](kungfu.c#L8256)
- **Write** [`$ACA1`](kungfu.s#L4410) [C](kungfu.c#L7311) · [`$AEB3`](kungfu.s#L4735) [C](kungfu.c#L7950) · [`$AF76`](kungfu.s#L4838) [C](kungfu.c#L8145) · [`$AFAA`](kungfu.s#L4871) [C](kungfu.c#L8217) · [`$AFD5`](kungfu.s#L4898) [C](kungfu.c#L8266)

## `$044A` · `flyerWaveDir`

- **Read** [`$AEE5`](kungfu.s#L4765) [C](kungfu.c#L8004) · [`$AFF4`](kungfu.s#L4916) [C](kungfu.c#L8298)
- **Write** [`$AEEA`](kungfu.s#L4767) [C](kungfu.c#L8006) · [`$AF5C`](kungfu.s#L4825) [C](kungfu.c#L8113) · [`$AFA5`](kungfu.s#L4869) [C](kungfu.c#L8215)

## `$0450` · `flyerPointY`

- **Read** [`$AC75`](kungfu.s#L4388) [C](kungfu.c#L7282) · [`$BA62`](kungfu.s#L6404) [C](kungfu.c#L10932)
- **Write** [`$8607`](kungfu.s#L1265) [C](kungfu.c#L2111)

## `$0454` · `flyerPattern`

- **Read** [`$AED2`](kungfu.s#L4754) [C](kungfu.c#L7986) · [`$AEF0`](kungfu.s#L4770) [C](kungfu.c#L8012)
- **Write** [`$AC94`](kungfu.s#L4404) [C](kungfu.c#L7305)

## `$045A` · `flyerDiveStep`

- **Read** [`$AF0C`](kungfu.s#L4783) [C](kungfu.c#L8036)
- **Write** [`$AEC2`](kungfu.s#L4744) [C](kungfu.c#L7966) · [`$AF2A`](kungfu.s#L4797) [C](kungfu.c#L8063) · [`$AF56`](kungfu.s#L4823) [C](kungfu.c#L8111) · [`$B2B3`](kungfu.s#L5339) [C](kungfu.c#L9123)

## `$0460` · `flyerDiveDir`

- **Read** [`$AF22`](kungfu.s#L4793) [C](kungfu.c#L8056) · [`$AF3B`](kungfu.s#L4805) [C](kungfu.c#L8075) · [`$B002`](kungfu.s#L4926) [C](kungfu.c#L8321) · [`$B010`](kungfu.s#L4932) [C](kungfu.c#L8331)
- **Read, modify and write** [`$AECE`](kungfu.s#L4749) [C](kungfu.c#L7975)
- **Write** [`$AEC5`](kungfu.s#L4745) [C](kungfu.c#L7967) · [`$AF27`](kungfu.s#L4795) [C](kungfu.c#L8058) · [`$AF59`](kungfu.s#L4824) [C](kungfu.c#L8112)

## `$0466` · `flyerWavePhase`

- **Read** [`$AEDB`](kungfu.s#L4759) [C](kungfu.c#L7994)
- **Write** [`$AEED`](kungfu.s#L4769) [C](kungfu.c#L8011)

## `$046C` · `flyerWaveFrac`

- **Read** [`$AFEB`](kungfu.s#L4912) [C](kungfu.c#L8290)
- **Write** [`$AFEE`](kungfu.s#L4913) [C](kungfu.c#L8291)

## `$0472` · `flyerState`

- **Read** [`$AFB6`](kungfu.s#L4880) [C](kungfu.c#L8232) · [`$AFC0`](kungfu.s#L4885) [C](kungfu.c#L8244)
- **Write** [`$AFAF`](kungfu.s#L4873) [C](kungfu.c#L8219) · [`$AFB9`](kungfu.s#L4881) [C](kungfu.c#L8233) · [`$AFC6`](kungfu.s#L4889) [C](kungfu.c#L8248) · [`$AFDE`](kungfu.s#L4902) [C](kungfu.c#L8270)

## `$0478` · `objSubStep`

- **Read** [`$AF17`](kungfu.s#L4788) [C](kungfu.c#L8045) · [`$B056`](kungfu.s#L4973) [C](kungfu.c#L8419) · [`$B194`](kungfu.s#L5153) [C](kungfu.c#L8784) · [`$B801`](kungfu.s#L6062) [C](kungfu.c#L10308)
- **Read, modify and write** [`$AF1C`](kungfu.s#L4790) [C](kungfu.c#L8051) · [`$B066`](kungfu.s#L4981) [C](kungfu.c#L8439)
- **Write** [`$AC0A`](kungfu.s#L4329) [C](kungfu.c#L7164) · [`$ACA4`](kungfu.s#L4411) [C](kungfu.c#L7312) · [`$B1BE`](kungfu.s#L5180) [C](kungfu.c#L8836) · [`$DA83`](kungfu.s#L10741) [C](kungfu.c#L18559)

## `$0480` · `objSubY`

- **Read** [`$AF32`](kungfu.s#L4801) [C](kungfu.c#L8067) · [`$B236`](kungfu.s#L5273) [C](kungfu.c#L9005)
- **Write** [`$AF35`](kungfu.s#L4802) [C](kungfu.c#L8068) · [`$B239`](kungfu.s#L5274) [C](kungfu.c#L9006)

## `$0486` · `objFallStep`

- **Read** [`$AD88`](kungfu.s#L4552) [C](kungfu.c#L7620) · [`$C79E`](kungfu.s#L8132) [C](kungfu.c#L13891)
- **Read, modify and write** [`$AD85`](kungfu.s#L4551) [C](kungfu.c#L7619)
- **Write** [`$AD91`](kungfu.s#L4556) [C](kungfu.c#L7628) · [`$ADCF`](kungfu.s#L4596) [C](kungfu.c#L7714)

## `$048E` · `hurryOn`

- **Read** [`$A70C`](kungfu.s#L3563) [C](kungfu.c#L5696)
- **Write** [`$C740`](kungfu.s#L8081) [C](kungfu.c#L13804)

## `$048F` · `bossDmcSfx`

- **Read** [`$8861`](kungfu.s#L1586) [C](kungfu.c#L2805)
- **Write** [`$8868`](kungfu.s#L1589) [C](kungfu.c#L2808) · [`$C4F5`](kungfu.s#L7739) [C](kungfu.c#L13227)

## `$0490` · `objWasHit`

- **Read** [`$BE4F`](kungfu.s#L6768) [C](kungfu.c#L11335)
- **Write** [`$B2A2`](kungfu.s#L5332) [C](kungfu.c#L9112) · [`$BE6E`](kungfu.s#L6786) [C](kungfu.c#L11381) · [`$C2D6`](kungfu.s#L7433) [C](kungfu.c#L12607)

## `$0496` · `playerHit`

- **Read** [`$A488`](kungfu.s#L3188) [C](kungfu.c#L4935) · [`$A82F`](kungfu.s#L3738) [C](kungfu.c#L6057)
- **Write** [`$A84D`](kungfu.s#L3754) [C](kungfu.c#L6078) · [`$C007`](kungfu.s#L7016) [C](kungfu.c#L11838) · [`$C3DF`](kungfu.s#L7592) [C](kungfu.c#L12931) · [`$C919`](kungfu.s#L8337) [C](kungfu.c#L14258) · [`$C9A8`](kungfu.s#L8408) [C](kungfu.c#L14399) · [`$CAFD`](kungfu.s#L8588) [C](kungfu.c#L14733) · [`$CB91`](kungfu.s#L8673) [C](kungfu.c#L14878) · [`$CDC2`](kungfu.s#L8997) [C](kungfu.c#L15441)

## `$0498` · `objSubX`

- **Read** [`$ADA4`](kungfu.s#L4568) [C](kungfu.c#L7654) · [`$B209`](kungfu.s#L5238) [C](kungfu.c#L8936)
- **Write** [`$ADA7`](kungfu.s#L4569) [C](kungfu.c#L7655) · [`$B20C`](kungfu.s#L5239) [C](kungfu.c#L8937)

## `$04A0` · `objHealth`

- **Read** [`$ACFD`](kungfu.s#L4473) [C](kungfu.c#L7445) · [`$B133`](kungfu.s#L5092) [C](kungfu.c#L8669) · [`$C22C`](kungfu.s#L7346) [C](kungfu.c#L12403) · [`$C462`](kungfu.s#L7664) [C](kungfu.c#L13071) · [`$C46F`](kungfu.s#L7672) [C](kungfu.c#L13084)
- **Read, modify and write** [`$A61E`](kungfu.s#L3421) [C](kungfu.c#L5409) · [`$CAB0`](kungfu.s#L8547) [C](kungfu.c#L14661)
- **Write** [`$AB39`](kungfu.s#L4204) [C](kungfu.c#L6922) · [`$B2B0`](kungfu.s#L5338) [C](kungfu.c#L9122) · [`$C476`](kungfu.s#L7675) [C](kungfu.c#L13087)

## `$04A5` · `bossHealth`

- **Read** [`$A740`](kungfu.s#L3596) [C](kungfu.c#L5762) · [`$C7B8`](kungfu.s#L8151) [C](kungfu.c#L13927) · [`$C80C`](kungfu.s#L8191) [C](kungfu.c#L13992) · [`$C818`](kungfu.s#L8198) [C](kungfu.c#L14007) · [`$C89A`](kungfu.s#L8272) [C](kungfu.c#L14138) · [`$D48B`](kungfu.s#L9852) [C](kungfu.c#L16898)
- **Read, modify and write** [`$C7C9`](kungfu.s#L8159) [C](kungfu.c#L13947)
- **Write** [`$85EC`](kungfu.s#L1253) [C](kungfu.c#L2092)

## `$04A6` · `playerHealth`

- **Read** [`$8812`](kungfu.s#L1547) [C](kungfu.c#L2686) · [`$8BD4`](kungfu.s#L2115) [C](kungfu.c#L3794) · [`$A48D`](kungfu.s#L3190) [C](kungfu.c#L4941) · [`$A826`](kungfu.s#L3733) [C](kungfu.c#L6044) · [`$A936`](kungfu.s#L3906) [C](kungfu.c#L6350) · [`$ACE1`](kungfu.s#L4456) [C](kungfu.c#L7406) · [`$C05E`](kungfu.s#L7067) [C](kungfu.c#L11928) · [`$CCA6`](kungfu.s#L8841) [C](kungfu.c#L15164)
- **Read, modify and write** [`$8BD9`](kungfu.s#L2118) [C](kungfu.c#L3801)
- **Write** [`$85EF`](kungfu.s#L1254) [C](kungfu.c#L2093) · [`$C52E`](kungfu.s#L7774) [C](kungfu.c#L13279) · [`$CCAD`](kungfu.s#L8844) [C](kungfu.c#L15167)

## `$04A8` · `objHitFacing`

- **Read** [`$AD75`](kungfu.s#L4543) [C](kungfu.c#L7604) · [`$ADAD`](kungfu.s#L4573) [C](kungfu.c#L7666)
- **Read, modify and write** [`$C2EC`](kungfu.s#L7442) [C](kungfu.c#L12620)
- **Write** [`$A62D`](kungfu.s#L3428) [C](kungfu.c#L5420) · [`$B2A7`](kungfu.s#L5334) [C](kungfu.c#L9114) · [`$C2E3`](kungfu.s#L7438) [C](kungfu.c#L12612) · [`$CAC8`](kungfu.s#L8559) [C](kungfu.c#L14680)

## `$04B0` · `objHitPlayer`

- **Read** [`$C389`](kungfu.s#L7540) [C](kungfu.c#L12829) · [`$CAD4`](kungfu.s#L8566) [C](kungfu.c#L14693)
- **Write** [`$C3E2`](kungfu.s#L7593) [C](kungfu.c#L12932) · [`$C42D`](kungfu.s#L7632) [C](kungfu.c#L13016) · [`$CAD0`](kungfu.s#L8563) [C](kungfu.c#L14687) · [`$CB00`](kungfu.s#L8589) [C](kungfu.c#L14734)

## `$04B5` · `hitThisFrame`

- **Read** [`$C4ED`](kungfu.s#L7736) [C](kungfu.c#L13220) · [`$C90D`](kungfu.s#L8332) [C](kungfu.c#L14249) · [`$CD9B`](kungfu.s#L8977) [C](kungfu.c#L15406)
- **Write** [`$C33F`](kungfu.s#L7501) [C](kungfu.c#L12739) · [`$C405`](kungfu.s#L7611) [C](kungfu.c#L12965) · [`$C8A8`](kungfu.s#L8281) [C](kungfu.c#L14157) · [`$C91C`](kungfu.s#L8338) [C](kungfu.c#L14259) · [`$C951`](kungfu.s#L8370) [C](kungfu.c#L14319) · [`$C984`](kungfu.s#L8393) [C](kungfu.c#L14372) · [`$CDC5`](kungfu.s#L8998) [C](kungfu.c#L15442) · [`$CDD9`](kungfu.s#L9008) [C](kungfu.c#L15454)

## `$04B6` · `attackLanded`

- **Read** [`$C295`](kungfu.s#L7400) [C](kungfu.c#L12537) · [`$C2AA`](kungfu.s#L7412) [C](kungfu.c#L12564)
- **Write** [`$C21A`](kungfu.s#L7335) [C](kungfu.c#L12380) · [`$C2D9`](kungfu.s#L7434) [C](kungfu.c#L12608)

## `$04B8` · `objMode`

- **Read** [`$B103`](kungfu.s#L5066) [C](kungfu.c#L8609) · [`$B4BE`](kungfu.s#L5622) [C](kungfu.c#L9574) · [`$C433`](kungfu.s#L7638) [C](kungfu.c#L13031)
- **Write** [`$B155`](kungfu.s#L5112) [C](kungfu.c#L8714) · [`$B16E`](kungfu.s#L5127) [C](kungfu.c#L8742) · [`$B18D`](kungfu.s#L5149) [C](kungfu.c#L8777) · [`$B1BB`](kungfu.s#L5179) [C](kungfu.c#L8835) · [`$D8F6`](kungfu.s#L10511) [C](kungfu.c#L18130) · [`$D927`](kungfu.s#L10539) [C](kungfu.c#L18186) · [`$D96E`](kungfu.s#L10583) [C](kungfu.c#L18268) · [`$D98C`](kungfu.s#L10601) [C](kungfu.c#L18303)

## `$04C0` · `popupPoints`

- **Read** [`$C60B`](kungfu.s#L7901) [C](kungfu.c#L13490)
- **Write** [`$8567`](kungfu.s#L1187) [C](kungfu.c#L2000) · [`$C46C`](kungfu.s#L7671) [C](kungfu.c#L13083) · [`$C5EE`](kungfu.s#L7883) [C](kungfu.c#L13452) · [`$C653`](kungfu.s#L7939) [C](kungfu.c#L13542)

## `$04C7` · `popupX`

- **Read** [`$C61A`](kungfu.s#L7909) [C](kungfu.c#L13502)
- **Write** [`$C5CD`](kungfu.s#L7865) [C](kungfu.c#L13420)

## `$04CE` · `popupY`

- **Read** [`$C61F`](kungfu.s#L7911) [C](kungfu.c#L13504)
- **Write** [`$C5E9`](kungfu.s#L7881) [C](kungfu.c#L13450)

## `$04D5` · `objPointsStep`

- **Read** [`$C566`](kungfu.s#L7805) [C](kungfu.c#L13324)
- **Write** [`$C2B5`](kungfu.s#L7417) [C](kungfu.c#L12576) · [`$CAC3`](kungfu.s#L8557) [C](kungfu.c#L14678)

## `$04DC` · `objDistance`

- **Read** [`$A6C3`](kungfu.s#L3520) [C](kungfu.c#L5617) · [`$B1E9`](kungfu.s#L5215) [C](kungfu.c#L8893) · [`$B9AA`](kungfu.s#L6296) [C](kungfu.c#L10738) · [`$B9FE`](kungfu.s#L6344) [C](kungfu.c#L10825) · [`$BF21`](kungfu.s#L6886) [C](kungfu.c#L11547) · [`$BF9C`](kungfu.s#L6958) [C](kungfu.c#L11713) · [`$C9D2`](kungfu.s#L8432) [C](kungfu.c#L14448) · [`$D09C`](kungfu.s#L9256) [C](kungfu.c#L15794) · [`$D201`](kungfu.s#L9452) [C](kungfu.c#L16187) · [`$D311`](kungfu.s#L9614) [C](kungfu.c#L16472) · [`$D50E`](kungfu.s#L9933) [C](kungfu.c#L17043) · [`$DA16`](kungfu.s#L10679) [C](kungfu.c#L18444)
- **Write** [`$B9E5`](kungfu.s#L6331) [C](kungfu.c#L10804) · [`$BA06`](kungfu.s#L6348) [C](kungfu.c#L10829)

## `$04E3` · `objDistanceHi`

- **Read** [`$A6BE`](kungfu.s#L3518) [C](kungfu.c#L5611) · [`$D097`](kungfu.s#L9254) [C](kungfu.c#L15788) · [`$D509`](kungfu.s#L9931) [C](kungfu.c#L17037)
- **Write** [`$B9FB`](kungfu.s#L6343) [C](kungfu.c#L10824)

## `$04EA` · `objLeftOfPlayer`

- **Read** [`$A6AC`](kungfu.s#L3507) [C](kungfu.c#L5586) · [`$B1A7`](kungfu.s#L5166) [C](kungfu.c#L8811)
- **Write** [`$BA1F`](kungfu.s#L6365) [C](kungfu.c#L10860) · [`$BA2E`](kungfu.s#L6373) [C](kungfu.c#L10870)

## `$04F6` · `missileTargetX`

- **Read** [`$B028`](kungfu.s#L4945) [C](kungfu.c#L8361) · [`$B038`](kungfu.s#L4953) [C](kungfu.c#L8380) · [`$B865`](kungfu.s#L6114) [C](kungfu.c#L10414) · [`$B875`](kungfu.s#L6122) [C](kungfu.c#L10433) · [`$DADB`](kungfu.s#L10794) [C](kungfu.c#L18647)
- **Write** [`$DABE`](kungfu.s#L10779) [C](kungfu.c#L18621) · [`$DADE`](kungfu.s#L10795) [C](kungfu.c#L18648)

## `$04FB` · `missileTargetXHi`

- **Read** [`$B021`](kungfu.s#L4942) [C](kungfu.c#L8354) · [`$B031`](kungfu.s#L4950) [C](kungfu.c#L8373) · [`$B85E`](kungfu.s#L6111) [C](kungfu.c#L10407) · [`$B86E`](kungfu.s#L6119) [C](kungfu.c#L10426)
- **Read, modify and write** [`$DAD5`](kungfu.s#L10790) [C](kungfu.c#L18640) · [`$DAE3`](kungfu.s#L10797) [C](kungfu.c#L18654)
- **Write** [`$DAC3`](kungfu.s#L10781) [C](kungfu.c#L18623)

## `$0500` · `scoreP1`

- **Read** [`$8671`](kungfu.s#L1322) [C](kungfu.c#L2209)
- **Write** [`$849C`](kungfu.s#L1062) [C](kungfu.c#L1769) · [`$8877`](kungfu.s#L1599) [C](kungfu.c#L2831) · [`$8C30`](kungfu.s#L2171) [C](kungfu.c#L3924)

## `$0507` · `scoreP2`

- **Read** [`$8683`](kungfu.s#L1335) [C](kungfu.c#L2235)
- **Write** [`$849F`](kungfu.s#L1063) [C](kungfu.c#L1770)

## `$0510` · `topScores`

- **Read** [`$CC0C`](kungfu.s#L8748) [C](kungfu.c#L15003)
- **Write** [`$CC29`](kungfu.s#L8766) [C](kungfu.c#L15046)

## `$051E` · `warmBootSig`

- **Read** [`$8298`](kungfu.s#L781) [C](kungfu.c#L1272)
- **Write** [`$82B4`](kungfu.s#L797) [C](kungfu.c#L1306)

## `$0520` · `scoreAdd`

- **Read** [`$CBAA`](kungfu.s#L8691) [C](kungfu.c#L14905)
- **Write** [`$CBC8`](kungfu.s#L8709) [C](kungfu.c#L14940)

## `$0527` · `scoreCarryDummy`

- **Write** [`$CBBE`](kungfu.s#L8702) [C](kungfu.c#L14927)

## `$0528` · `scorePpuHi`

- **Read** [`$CBD3`](kungfu.s#L8717) [C](kungfu.c#L14955)
- **Write** [`$8693`](kungfu.s#L1344) [C](kungfu.c#L2251)

## `$0529` · `scorePpuLo`

- **Read** [`$CBDA`](kungfu.s#L8720) [C](kungfu.c#L14958)
- **Write** [`$868E`](kungfu.s#L1341) [C](kungfu.c#L2248)

## `$052A` · `topScorePpuHi`

- **Read** [`$CC41`](kungfu.s#L8783) [C](kungfu.c#L15076)
- **Write** [`$865D`](kungfu.s#L1311) [C](kungfu.c#L2184)

## `$052B` · `topScorePpuLo`

- **Read** [`$CC48`](kungfu.s#L8786) [C](kungfu.c#L15079)
- **Write** [`$8662`](kungfu.s#L1313) [C](kungfu.c#L2186)

## `$052D` · `extraLifeGiven`

- **Read** [`$CCEF`](kungfu.s#L8884) [C](kungfu.c#L15257)
- **Read, modify and write** [`$CD01`](kungfu.s#L8892) [C](kungfu.c#L15273)
- **Write** [`$843A`](kungfu.s#L1008) [C](kungfu.c#L1672)

## `$052F` · `oamFillByte`

- **Read** [`$8A92`](kungfu.s#L1923) [C](kungfu.c#L3442)
- **Write** [`$851E`](kungfu.s#L1136) [C](kungfu.c#L1910)

## `$0530` · `score`

- **Read** [`$8874`](kungfu.s#L1598) [C](kungfu.c#L2830) · [`$8C2D`](kungfu.s#L2170) [C](kungfu.c#L3923) · [`$CBA7`](kungfu.s#L8690) [C](kungfu.c#L14904) · [`$CC09`](kungfu.s#L8747) [C](kungfu.c#L15002) · [`$CC26`](kungfu.s#L8765) [C](kungfu.c#L15045)
- **Write** [`$8674`](kungfu.s#L1323) [C](kungfu.c#L2210) · [`$8686`](kungfu.s#L1336) [C](kungfu.c#L2236) · [`$CBAD`](kungfu.s#L8692) [C](kungfu.c#L14906)

## `$0537` · `demoMode`

- **Read** [`$835E`](kungfu.s#L883) [C](kungfu.c#L1456) · [`$84BF`](kungfu.s#L1081) [C](kungfu.c#L1802) · [`$84CA`](kungfu.s#L1085) [C](kungfu.c#L1810) · [`$84E3`](kungfu.s#L1098) [C](kungfu.c#L1826) · [`$8559`](kungfu.s#L1176) [C](kungfu.c#L1976) · [`$869D`](kungfu.s#L1350) [C](kungfu.c#L2259) · [`$86C4`](kungfu.s#L1378) [C](kungfu.c#L2314) · [`$8742`](kungfu.s#L1447) [C](kungfu.c#L2430) · [`$8786`](kungfu.s#L1483) [C](kungfu.c#L2508) · [`$879A`](kungfu.s#L1494) [C](kungfu.c#L2536) · [`$88CE`](kungfu.s#L1655) [C](kungfu.c#L2928) · [`$9014`](kungfu.s#L2714) [C](kungfu.c#L4896) · [`$B253`](kungfu.s#L5292) [C](kungfu.c#L9044) · [`$C5AC`](kungfu.s#L7846) [C](kungfu.c#L13390) · [`$CCE8`](kungfu.s#L8880) [C](kungfu.c#L15249)
- **Write** [`$82AF`](kungfu.s#L795) [C](kungfu.c#L1304) · [`$846C`](kungfu.s#L1035) [C](kungfu.c#L1716) · [`$8951`](kungfu.s#L1731) [C](kungfu.c#L3091)

## `$0538` · `gameStartedUnused`

- **Write** [`$84A7`](kungfu.s#L1067) [C](kungfu.c#L1778)

## `$0539` · `demoInputTime`

- **Read** [`$8DE8`](kungfu.s#L2395) [C](kungfu.c#L4294)
- **Read, modify and write** [`$8E06`](kungfu.s#L2408) [C](kungfu.c#L4314)
- **Write** [`$84DE`](kungfu.s#L1096) [C](kungfu.c#L1824) · [`$8DF4`](kungfu.s#L2400) [C](kungfu.c#L4303)

## `$053B` · `modeFlag`

- **Read** [`$847B`](kungfu.s#L1045) [C](kungfu.c#L1739) · [`$8738`](kungfu.s#L1443) [C](kungfu.c#L2422) · [`$8933`](kungfu.s#L1713) [C](kungfu.c#L3057) · [`$89DF`](kungfu.s#L1813) [C](kungfu.c#L3236) · [`$8B8A`](kungfu.s#L2071) [C](kungfu.c#L3703) · [`$8C06`](kungfu.s#L2146) [C](kungfu.c#L3859)
- **Read, modify and write** [`$8C18`](kungfu.s#L2154) [C](kungfu.c#L3883)
- **Write** [`$842B`](kungfu.s#L1001) [C](kungfu.c#L1665) · [`$8477`](kungfu.s#L1041) [C](kungfu.c#L1729) · [`$8484`](kungfu.s#L1049) [C](kungfu.c#L1751) · [`$86B7`](kungfu.s#L1370) [C](kungfu.c#L2299) · [`$873F`](kungfu.s#L1446) [C](kungfu.c#L2429) · [`$889B`](kungfu.s#L1619) [C](kungfu.c#L2866) · [`$8938`](kungfu.s#L1716) [C](kungfu.c#L3063) · [`$89E4`](kungfu.s#L1815) [C](kungfu.c#L3238) · [`$8B84`](kungfu.s#L2064) [C](kungfu.c#L3690) · [`$8BAB`](kungfu.s#L2090) [C](kungfu.c#L3751)

## `$053C` · `startMusicPlayed`

- **Read** [`$86E7`](kungfu.s#L1397) [C](kungfu.c#L2344)
- **Write** [`$8442`](kungfu.s#L1011) [C](kungfu.c#L1675) · [`$86F0`](kungfu.s#L1401) [C](kungfu.c#L2352)

## `$0600` · `sprListA`

- **Read** [`$8A36`](kungfu.s#L1862) [C](kungfu.c#L3342) · [`$8ABB`](kungfu.s#L1949) [C](kungfu.c#L3493)
- **Write** [`$8CF4`](kungfu.s#L2257) [C](kungfu.c#L4058) · [`$8D08`](kungfu.s#L2269) [C](kungfu.c#L4080) · [`$8D36`](kungfu.s#L2293) [C](kungfu.c#L4122) · [`$8D4F`](kungfu.s#L2303) [C](kungfu.c#L4146) · [`$8D8C`](kungfu.s#L2337) [C](kungfu.c#L4201) · [`$8F2B`](kungfu.s#L2579) [C](kungfu.c#L4681) · [`$B387`](kungfu.s#L5464) [C](kungfu.c#L9349) · [`$B404`](kungfu.s#L5524) [C](kungfu.c#L9427) · [`$B439`](kungfu.s#L5549) [C](kungfu.c#L9459) · [`$B491`](kungfu.s#L5595) [C](kungfu.c#L9524) · [`$B693`](kungfu.s#L5883) [C](kungfu.c#L10022) · [`$B69F`](kungfu.s#L5889) [C](kungfu.c#L10028) · [`$B6A7`](kungfu.s#L5893) [C](kungfu.c#L10032) · [`$B6AD`](kungfu.s#L5896) [C](kungfu.c#L10035) · [`$B778`](kungfu.s#L5977) [C](kungfu.c#L10154) · [`$D4B6`](kungfu.s#L9875) [C](kungfu.c#L16939)

## `$06D0` · `sprListB`

- **Read** [`$8A55`](kungfu.s#L1883) [C](kungfu.c#L3376)
- **Write** [`$B520`](kungfu.s#L5675) [C](kungfu.c#L9667) · [`$B5B6`](kungfu.s#L5752) [C](kungfu.c#L9785) · [`$B5C2`](kungfu.s#L5758) [C](kungfu.c#L9791) · [`$B5C9`](kungfu.s#L5762) [C](kungfu.c#L9795) · [`$B5CF`](kungfu.s#L5765) [C](kungfu.c#L9798) · [`$B602`](kungfu.s#L5794) [C](kungfu.c#L9854) · [`$B929`](kungfu.s#L6229) [C](kungfu.c#L10637) · [`$B988`](kungfu.s#L6274) [C](kungfu.c#L10703) · [`$B98E`](kungfu.s#L6277) [C](kungfu.c#L10706) · [`$B994`](kungfu.s#L6280) [C](kungfu.c#L10709) · [`$B99A`](kungfu.s#L6283) [C](kungfu.c#L10712) · [`$C040`](kungfu.s#L7050) [C](kungfu.c#L11901) · [`$C046`](kungfu.s#L7053) [C](kungfu.c#L11904) · [`$C04D`](kungfu.s#L7056) [C](kungfu.c#L11907) · [`$C054`](kungfu.s#L7059) [C](kungfu.c#L11910) · [`$C1D9`](kungfu.s#L7291) [C](kungfu.c#L12302) · [`$C1DF`](kungfu.s#L7294) [C](kungfu.c#L12305) · [`$C1E6`](kungfu.s#L7297) [C](kungfu.c#L12308) · [`$C1ED`](kungfu.s#L7300) [C](kungfu.c#L12311) · [`$C628`](kungfu.s#L7916) [C](kungfu.c#L13512) · [`$C631`](kungfu.s#L7920) [C](kungfu.c#L13516) · [`$C63A`](kungfu.s#L7925) [C](kungfu.c#L13521) · [`$C640`](kungfu.s#L7928) [C](kungfu.c#L13524) · [`$D823`](kungfu.s#L10394) [C](kungfu.c#L17922) · [`$D829`](kungfu.s#L10397) [C](kungfu.c#L17925) · [`$D82F`](kungfu.s#L10400) [C](kungfu.c#L17928) · [`$D836`](kungfu.s#L10403) [C](kungfu.c#L17931) · [`$D8C7`](kungfu.s#L10485) [C](kungfu.c#L18087) · [`$D8CD`](kungfu.s#L10488) [C](kungfu.c#L18090) · [`$D8D4`](kungfu.s#L10491) [C](kungfu.c#L18093) · [`$D8DB`](kungfu.s#L10494) [C](kungfu.c#L18096)

## `$0730` · `sprListC`

- **Read** [`$8A74`](kungfu.s#L1904) [C](kungfu.c#L3410)
- **Write** [`$BA65`](kungfu.s#L6405) [C](kungfu.c#L10933)

## `$07C0` · `sq2NoteLen`

- **Read** [`$FC03`](kungfu.s#L11419) [C](kungfu.c#L19753)
- **Write** [`$FBD3`](kungfu.s#L11391) [C](kungfu.c#L19690)

## `$07C2` · `sq2NoteTimer`

- **Read** [`$FBED`](kungfu.s#L11406) [C](kungfu.c#L19723)
- **Read, modify and write** [`$FBA5`](kungfu.s#L11364) [C](kungfu.c#L19627)
- **Write** [`$FB95`](kungfu.s#L11357) [C](kungfu.c#L19617) · [`$FC06`](kungfu.s#L11420) [C](kungfu.c#L19754)

## `$07C3` · `sq1EnvStep`

- **Read** [`$FC5A`](kungfu.s#L11465) [C](kungfu.c#L19860)
- **Read, modify and write** [`$FC5F`](kungfu.s#L11467) [C](kungfu.c#L19866)
- **Write** [`$FC47`](kungfu.s#L11455) [C](kungfu.c#L19840)

## `$07C6` · `sq1NoteTimer`

- **Read, modify and write** [`$FC25`](kungfu.s#L11437) [C](kungfu.c#L19796)
- **Write** [`$FB98`](kungfu.s#L11358) [C](kungfu.c#L19618) · [`$FC39`](kungfu.s#L11447) [C](kungfu.c#L19821)

## `$07C8` · `triNoteLen`

- **Read** [`$FC9A`](kungfu.s#L11498) [C](kungfu.c#L19937)
- **Write** [`$FC7E`](kungfu.s#L11482) [C](kungfu.c#L19907)

## `$07CA` · `triNoteTimer`

- **Read, modify and write** [`$FC6C`](kungfu.s#L11474) [C](kungfu.c#L19883)
- **Write** [`$FB9B`](kungfu.s#L11359) [C](kungfu.c#L19619) · [`$FC9D`](kungfu.s#L11499) [C](kungfu.c#L19938)

## `$07D8` · `noiseSfxPlaying`

- **Read** [`$F8BB`](kungfu.s#L10982) [C](kungfu.c#L18938) · [`$F9F0`](kungfu.s#L11152) [C](kungfu.c#L19253)
- **Write** [`$F9DD`](kungfu.s#L11142) [C](kungfu.c#L19228) · [`$FA32`](kungfu.s#L11193) [C](kungfu.c#L19335)

## `$07D9` · `dmcSfxPlaying`

- **Read** [`$FA8A`](kungfu.s#L11215) [C](kungfu.c#L19346) · [`$FAA0`](kungfu.s#L11226) [C](kungfu.c#L19372)
- **Write** [`$FAF2`](kungfu.s#L11265) [C](kungfu.c#L19438) · [`$FB08`](kungfu.s#L11279) [C](kungfu.c#L19477) · [`$FB12`](kungfu.s#L11284) [C](kungfu.c#L19485)

## `$07DA` · `dmcSfxTimer`

- **Read, modify and write** [`$FA93`](kungfu.s#L11220) [C](kungfu.c#L19359) · [`$FAEB`](kungfu.s#L11261) [C](kungfu.c#L19431)
- **Write** [`$FAB2`](kungfu.s#L11234) [C](kungfu.c#L19392) · [`$FAC1`](kungfu.s#L11241) [C](kungfu.c#L19402) · [`$FAD0`](kungfu.s#L11248) [C](kungfu.c#L19412) · [`$FADF`](kungfu.s#L11255) [C](kungfu.c#L19422) · [`$FB17`](kungfu.s#L11286) [C](kungfu.c#L19487)

## `$07DC` · `musicNoisePos`

- **Read** [`$FCB6`](kungfu.s#L11512) [C](kungfu.c#L19969)
- **Read, modify and write** [`$FCB9`](kungfu.s#L11513) [C](kungfu.c#L19970)
- **Write** [`$FB90`](kungfu.s#L11355) [C](kungfu.c#L19615)

## `$07DD` · `noiseNoteTimer`

- **Read, modify and write** [`$FCB1`](kungfu.s#L11510) [C](kungfu.c#L19963)
- **Write** [`$FB9E`](kungfu.s#L11360) [C](kungfu.c#L19620) · [`$FCC1`](kungfu.s#L11516) [C](kungfu.c#L19977)

## `$07DF` · `sq2EnvStep`

- **Read** [`$FC13`](kungfu.s#L11428) [C](kungfu.c#L19773)
- **Read, modify and write** [`$FC18`](kungfu.s#L11430) [C](kungfu.c#L19779)
- **Write** [`$FBE8`](kungfu.s#L11404) [C](kungfu.c#L19721)

## `$07E3` · `sq2SfxTimer`

- **Read** [`$F93A`](kungfu.s#L11059) [C](kungfu.c#L19090)
- **Read, modify and write** [`$F958`](kungfu.s#L11077) [C](kungfu.c#L19121)
- **Write** [`$F92E`](kungfu.s#L11053) [C](kungfu.c#L19081) · [`$F94C`](kungfu.s#L11071) [C](kungfu.c#L19112)

## `$07E8` · `bgmPart`

- **Read** [`$FB5F`](kungfu.s#L11330) [C](kungfu.c#L19577)
- **Read, modify and write** [`$FB5C`](kungfu.s#L11329) [C](kungfu.c#L19576)
- **Write** [`$FB53`](kungfu.s#L11324) [C](kungfu.c#L19564)

## `$07E9` · `noiseSfxTimer`

- **Read** [`$F9BE`](kungfu.s#L11121) [C](kungfu.c#L19191) · [`$F9CE`](kungfu.s#L11131) [C](kungfu.c#L19207) · [`$FA07`](kungfu.s#L11168) [C](kungfu.c#L19294)
- **Read, modify and write** [`$FA26`](kungfu.s#L11187) [C](kungfu.c#L19325)
- **Write** [`$F9BB`](kungfu.s#L11119) [C](kungfu.c#L19186) · [`$F9CB`](kungfu.s#L11129) [C](kungfu.c#L19202) · [`$FA04`](kungfu.s#L11166) [C](kungfu.c#L19289) · [`$FA14`](kungfu.s#L11177) [C](kungfu.c#L19309)

## `$07EB` · `dmcSfxStep`

- **Read** [`$FA9D`](kungfu.s#L11225) [C](kungfu.c#L19371)
- **Read, modify and write** [`$FA98`](kungfu.s#L11223) [C](kungfu.c#L19365)
- **Write** [`$FB0D`](kungfu.s#L11281) [C](kungfu.c#L19479)
