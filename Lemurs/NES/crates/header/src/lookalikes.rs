//! Boards that old tools gave the same number, or that differ in one wire.

/// Each group shares registers, or a history of wrong numbers. Sources: the
/// pages of these mappers at https://www.nesdev.org/wiki/Mapper
const GROUPS: [&[u16]; 30] = [
    &[0, 3, 185, 87, 101],
    &[1, 155, 105],
    &[2, 71, 180, 94, 30, 232],
    &[3, 66, 11, 148, 79, 113, 146, 87, 185, 184],
    &[
        4, 206, 118, 119, 74, 191, 192, 194, 195, 245, 37, 47, 12, 76, 88, 95, 154, 115, 182, 114,
    ],
    &[7, 34, 39, 241],
    &[11, 144, 234, 66, 140],
    &[16, 153, 157, 159, 18],
    &[19, 210, 129],
    &[21, 22, 23, 25, 27, 252, 253, 272],
    &[24, 26],
    &[32, 65],
    &[33, 48],
    &[34, 177, 39, 241],
    &[36, 132, 173, 172],
    &[64, 158],
    &[66, 140, 11, 86, 144],
    &[67, 68, 69],
    &[70, 152, 78],
    &[72, 92],
    &[78, 70, 152],
    &[79, 146, 113, 148, 149, 133],
    &[80, 82, 207, 552],
    &[86, 87, 140, 101],
    &[88, 154, 206, 76],
    &[90, 209, 211, 35],
    &[112, 113, 4],
    &[121, 187, 189, 208, 123],
    &[150, 243],
    &[163, 162, 164, 178],
];

/// The mappers that could hide behind a number, without the number itself.
pub fn of(mapper: u16) -> impl Iterator<Item = u16> {
    let groups = GROUPS.iter().filter(move |group| group.contains(&mapper));
    groups
        .flat_map(|group| group.iter().copied())
        .filter(move |&other| other != mapper)
}
