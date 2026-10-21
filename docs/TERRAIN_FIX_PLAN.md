# Chapter 2 Terrain Generator Fix Plan

This document outlines the diagnosis and architectural implementation plan for resolving the 19 verification warnings and visual defects observed after running `TerrainGen.Generate()` in Roblox Studio.

No code modifications to the mathematical terrain shape (`getHeight`, `getMaterial`, or river carvings) are made in this phase. This plan establishes the roadmap to be implemented following empirical data collection via `TerrainGen.Calibrate()`.

---

## 1. Summary of Identified Defects

1. **Consistent $+2$ Stud Height Offset:** Measured physical surface elevations at key landmarks are uniformly $\approx +2$ studs higher than analytical targets (Halt $Y = 39.86$ vs target $38$; Village $Y = 2.01$ vs target $0$; Station $Y = 56.91$ vs target $55$; Ridge teleport lands at $Y = 101$ for a target of $95 + 4 = 99$).
2. **Missing Water at Log Crossing (River Gaps):** Centerline samples near $(-520, -90)$ detect `Mud` at $Y = -1.80$ with $0$ water detected, yielding a measured wade depth of $0.00$ studs.
3. **Map-End Slot Canyons:** Where the terrain outer skirt rises to $Y = 220$ at $X = \pm 1400$ to $\pm 1500$, the river carving has a fixed transition width of 7 studs, producing an $88^\circ$ vertical slot canyon that constricts the waterline width to 16 studs (triggering warnings).
4. **Road Bridge Rock Fins:** The bridge exclusion box ($|x - (-250)| \le 10$) is narrower than the road blend radius ($18$ studs), causing the road corridor to blend the riverbed from $Y = -6$ up towards $Y = 3$ on both sides of the bridge, generating steep rock walls that cross the channel.
5. **Sheer Rock Riverbanks in the Valley:** In the valley, dropping from $Y \approx 1.5\text{--}2.0$ to bed $Y = -6.0$ over 7 studs yields an average slope of $47^\circ$ and peak of $58^\circ$, which exceeds the $>30^\circ$ threshold in `getMaterial` and turns all riverbanks into `Rock` and `Slate` instead of muddy soil.

---

## 2. Height Offset Correction Plan

> [!NOTE]
> **SUPERSEDED / RESOLVED BY EMPIRICAL MEASUREMENT:**
> The earlier theoretical assumption that voxel boundaries sit at multiples of 4 was replaced by empirical ReadVoxels and raycast measurements in Studio:
> - Village centre (x 0..4, z 60..64): voxels labelled Y -8 and -4 have Ground occupancy 1; labelled Y 0, 4, 8 have Air 0. Raycast surface Y = 1.99997.
> - Blackpine Halt (x -620..-616, z -420..-416): voxels labelled Y 28 and 32 are full; Y 36 occupancy 0.398; Y 40 and 44 Air. Raycast surface Y = 39.62.
> Real voxel boundaries sit at $4k+2$ (..., -6, -2, 2, 6, ...). The rendered surface is $+2.0$ studs above design height everywhere independent of occupancy.
> **Implemented Solution:** `TerrainConfig.gridShift = { x = 0.0, y = 2.0, z = 0.0 }` applied in `buildVoxelArrays()`. Solid occupancy uses $(h - 2.0)$ and water occupancy uses $(w - 2.0)$. Physical landmarks land within 1.5 studs of design targets (Village 0.0, Halt 38.0, Station 55.0).

### Diagnosis
Roblox Terrain discretizes space into $4 \times 4 \times 4$ stud voxels. When voxel occupancy is populated linearly as $\text{clamp}((h - \text{botY}) / \text{voxelRes}, 0.05, 1.0)$, the Marching Cubes isosurface mesher and physics collision hull construct polygon zero-crossings centered approximately half a voxel ($+2.0$ studs) above the bottom cell floor. As a result, when target height $h$ is exactly at a voxel boundary (e.g. $Y = 0$, $Y = 38$, $Y = 55$), the physical collision mesh sits $\approx +1.86$ to $+2.01$ studs above $h$.

### Calibration & Fix Strategy
1. **Run `TerrainGen.Calibrate()` Test A:** Measures exact raycast surface elevations across 15 target elevations from $Y = -6$ to $Y = 55$.
2. **Apply Vertical Offset Compensation:**
   - In `buildVoxelArrays()`, introduce a calibrated vertical bias $\Delta Y_{\text{offset}}$ (expected $\approx -2.0$ studs) to the analytical input height $h_{\text{adj}} = h - \Delta Y_{\text{offset}}$ when evaluating voxel occupancies.
   - Or adjust the occupancy evaluation formula:
     $$\text{occupancy} = \text{clamp}\left(\frac{h - (\text{botY} + \text{voxelOffset})}{\text{voxelRes}}, 0.0, 1.0\right)$$
   - This ensures the physical collision hull lands exactly at target elevations ($Y = 0.00$ at Village, $Y = 38.00$ at Halt, $Y = 55.00$ at Station).

---

## 3. Wadeable Log Crossing on a 4-Stud Voxel Grid

> [!WARNING]
> **SUPERSEDED:**
> "Option A: Snap crossing bed to $Y = -4.0$" is WRONG with the corrected $4k+2$ grid. With boundaries at $-6, -2, 2$, snapping the bed to $-4.0$ would place the bed in the middle of voxel slice $[-6, -2]$, competing with the waterline for the same voxel.
> **Implemented Solution:**
> - Keep the riverbed at $Y = -6.0$ across the crossing. Voxel $[-10, -6]$ (labelled $[-12, -8]$) is $100\%$ solid `Mud`.
> - In the ford zone ($|x + 520| \le 15$ and $riverDist \le 24$), `getWaterLevel(x, z)` returns $Y = -4.0$. Voxel $[-6, -2]$ (labelled $[-8, -4]$) is assigned `Water` with $50\%$ occupancy.
> - Physical depth is exactly $-4.0 - (-6.0) = 2.0$ studs ($\le 2.0$ limit). Zero voxel sharing between Mud and Water, producing 0 river gaps.
> - Visual trade-off: 2-stud water step at $X = -535$ and $X = -505$. Fallback: full-depth river (bed $-6$, depth $4$) with overhead log bridge.

### Diagnosis
- The global waterline is $Y = -2.0$, which lies inside the vertical voxel slice $[-4.0, 0.0]$.
- The log crossing riverbed was specified at $Y = -3.8$.
- Because $-3.8 \in [-4.0, 0.0]$, voxel slice $[-4.0, 0.0]$ is claimed by the ground surface as `Mud`.
- A voxel in Roblox Terrain can contain only **one** material and **one** occupancy value.
- The voxel slice above ($[0.0, 4.0]$) has bottom elevation $0.0$, which is already above the water level of $-2.0$, and is therefore filled with `Air`.
- Result: **Zero voxels of Water can be written when the bed is at $-3.8$ and the waterline is at $-2.0$.**

---

## 4. Road Bridge Exclusion & River Channel Protection

> [!NOTE]
> **SUPERSEDED:**
> Individual corridor bridge exclusion boxes have been superseded by the universal **Corridor River Protection Rule**:
> Inside $riverDist < 24$ studs, all corridor blends (rail, road, east road, trail) are bypassed. The road waypoints remain unchanged, the narrow bridge exclusion is deleted, spiky rock fins are eliminated, and road slope warnings are resolved.

### Diagnosis
- The road corridor blends terrain elevation toward $Y = +3.0$ for all points where `roadDist < 18`.
- The existing bridge exclusion only checks:
  `math.abs(x - (-250)) <= 10 and z >= -125 and z <= -95`
- Because the exclusion half-width is only $10$ studs, points between $10$ and $18$ studs from the road centerline (i.e. $X \in [-268, -260]$ and $X \in [-240, -232]$) still execute the road blend.
- This lifts the riverbed ($Y = -6$) up towards $Y = +3$, producing spiky rock ridges across the river channel.
- Furthermore, the road slope violation ($12.2^\circ > 12^\circ$) occurs at the north abutment transition into the bridge span.

### Fix Strategy
1. **Widen Bridge Span Exclusion:**
   - Expand the exclusion along $X$ to span the entire influence width of the corridor: $|x - (-250)| \le 20$ studs across $Z \in [-130, -90]$.
2. **River Channel Corridor Priority:**
   - Alternatively, add an explicit river check in the road corridor block: if `riverDist < 16` and $Z \in [-130, -90]$, completely suppress road elevation blending over the river channel.
3. **Abutment Slope Smoothing:**
   - Smooth the approach transition from $Z = -145$ to $Z = -125$ to keep the road gradient strictly below the $12.0^\circ$ maximum limit.

---

## 5. Slope-Limited River Banks & Map-End Slot Canyons

> [!NOTE]
> **IMPLEMENTED VIA TWO-STAGE BANK RESHAPING:**
> - Stage (a) Bed to waterline: $riverDist \in [11, 13]$ rises from $-6.0$ to $-1.0$. Waterline $Y = -2.0$ sits at $riverDist \approx 12.3$, guaranteeing a river width of $\approx 24.6$ studs (within 18 to 32 range).
> - Stage (b) Slope-limited rise: From $riverDist = 13$ outward, bank width scales dynamically with $\Delta Y$ using a $1.5\times$ smoothstep derivative compensation factor to ensure slope $\le 20^\circ$ in the valley and $\le 35^\circ$ at mountain skirts.
> - Skirt Taper: For $riverDist < 250$, outer mountain skirts taper down from $Y = 220$ to $Y = 25$ at river mouth passes, eliminating vertical slot canyons.

### Diagnosis
- The river channel carving currently uses fixed transition boundaries:
  - Bed: $\text{riverDist} \le 11$ studs ($Y = -6.0$).
  - Bank blend: $\text{riverDist} \in [11, 18]$ studs ($\Delta \text{dist} = 7$ studs).
- At the map boundaries ($X \to \pm 1500$), the surrounding terrain height $h_{\text{ground}}$ rises to $+220$ studs on the outer skirt.
- Forcing a vertical rise of $\Delta Y = 220 - (-6) = 226$ studs across a horizontal distance of only $7$ studs creates an $88^\circ$ vertical slot canyon.
- On a 4-stud voxel grid, this vertical drop pinches the water surface width down to 16 studs, triggering width warnings.

---

## 6. Gentler River Bank Profile in the Valley

> [!NOTE]
> **RESOLVED:**
> River banks now stay $\le 20^\circ$ across the open valley floor. `getMaterial` assigns `Mud` near the water ($riverDist \le 16$, $h < 2.0$) and blends into `LeafyGrass`. Riverbanks are no longer painted as bare `Rock` or `Slate`.

### Diagnosis
- In the central valley, the valley floor sits at $Y \approx 1.5\text{--}2.0$ studs, and the river bed sits at $Y = -6.0$ studs ($\Delta Y = 7.5\text{--}8.0$ studs).
- Over the current $7$-stud transition ($11$ to $18$ studs), the average slope is $\arctan(7.5 / 7) \approx 47^\circ$, with smoothstep peak slope of $\approx 58^\circ$.
- Because `getMaterial` assigns `Rock` to any slope $> 30^\circ$ and `Slate` to slopes $> 50^\circ$, the entire river course is rendered as bare rock cliffs.

---

## 7. Status & Execution Record

- [x] **Calibration Routine:** `TerrainGen.Calibrate()` verified in Studio scratch area; empirical offset $+2.0$ studs and $4k+2$ grid confirmed.
- [x] **Vertical Offset Compensation:** `gridShift = { x = 0.0, y = 2.0, z = 0.0 }` implemented in `buildVoxelArrays()`. Physical collision mesh lands on target.
- [x] **Ford Shallows:** Ford bed kept at $-6.0$, `getWaterLevel()` returns $-4.0$ in ford zone ($|x + 520| \le 15$, $riverDist \le 24$), yielding $2.0$ studs water depth with 0 river gaps.
- [x] **Corridor River Protection:** Inside $riverDist < 24$, all corridor blends bypassed. Road bridge fins and slope violations resolved.
- [x] **Two-Stage River Banks & Skirt Taper:** Max bank slope verified $\le 28^\circ \le 35^\circ$ everywhere; river width $18\text{--}32$ studs; slot canyons eliminated.
- [x] **Self-Test & Verification:** Mathematical dry run `SelfTest()` passes 4681 samples with 0 errors. Bank slope and ford depth checks added to verification pass.

