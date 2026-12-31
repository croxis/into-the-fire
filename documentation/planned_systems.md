# Planned star systems

Reference for when these systems are added. The game does not read this file. What other sources call each
star is in [star_name_sources.md](star_name_sources.md).

A value that is missing or unknown is left empty. Add columns as new things are considered.

## Choosing stars

- A homeworld's star is generally a main sequence star of class F, G or K; class M is possible (owner,
  2026-12-31).
- Ragesh, a Centauri colony, must be at most one or two jumps from a Narn system (owner, 2026-12-31).

## Stars

| Real name | Fiction name | Catalogue name (`star_name`) |
|---|---|---|
| 82 Eridani | Narn | 82 G. Eri |
| Iota Centauri | Centauri Prime | Kulou |
| Epsilon Indi | | |

The catalogue name is the star's `proper` value in `addons/star_field/databases/`.

## Centauri Prime: possible alternatives

Possible alternatives to Iota Centauri (owner, 2026-12-31); none is chosen. The first five are in Centaurus,
and are class F-K main sequence in the game's catalogue unless the note says otherwise. Distances are in
light years, from the catalogue's positions; "Ragesh?" is Epsilon Indi, which only fan sources give.

| Star | Class | From Epsilon Eridani | From 82 Eridani | From Ragesh? | Note |
|---|---|---|---|---|---|
| 1 Centauri (HIP 67153) | F3 V | 70.1 | 69.3 | 61.6 | Spectroscopic binary, 9.9 day orbit (Wikipedia) |
| HIP 64408 (HD 114613) | G3 V | 72.9 | 70.9 | 65.2 | Wikipedia lists it as a G4 subgiant |
| HIP 69671 | G1 V | 74.4 | 71.2 | 64.1 | No close companion flagged by Gaia |
| HIP 61451 | K4 V | 76.1 | 74.3 | 70.0 | Gaia flags it as non-single |
| HIP 56153 | K4 V | 75.3 | 68.7 | 69.0 | No close companion flagged by Gaia |
| Zeta Tucanae | F9 V | 25.4 | 15.8 | 17.2 | Not in Centaurus; far nearer Babylon 5 than the show's 75 |

Wide companions have not been checked. The NASA Exoplanet Archive listed no planets for the first five on
2026-12-31.

## Exoplanets

One row per discovered or candidate planet, joined to the stars by real name. Mass is in Earth masses,
radius in Earth radii, semimajor axis in AU, orbital period in days and inclination in degrees.

| Real name | Status | Mass | Radius | Semimajor axis | Orbital period | Eccentricity | Inclination |
|---|---|---|---|---|---|---|---|
| 82 Eridani | | 2.15 | | 0.1257 | 18.3 | 0.064 | |
| 82 Eridani | | 2.98 | | 0.3625 | 89.68 | 0.077 | |
| 82 Eridani | | 5.82 | | 1.3541 | 647.6 | 0.45 | |
| Epsilon Indi | Confirmed | 2065.88 | 11.6 | 15.76 | 25450 | 0.25 | 102.18 |

### Notes

- **Epsilon Indi** (K5 V): one planet, Epsilon Indi Ab, from the NASA Exoplanet Archive's default solution
  (Sanghi et al. 2026, [arXiv:2603.08787](https://arxiv.org/abs/2603.08787)), read 2026-12-31. The radius is
  1.038 Jupiter radii from [Wikipedia](https://en.wikipedia.org/wiki/Epsilon_Indi), converted; the planet does
  not transit as far as these sources say, so treat it as a model value. Other published orbits disagree:
  semimajor axis 11.55 to 28.4 AU, period about 45 to 171 years, and one (2019) has inclination 64 degrees.
- Epsilon Indi also has two brown dwarfs, Ba and Bb, orbiting each other about 1,460 AU out (projected).
