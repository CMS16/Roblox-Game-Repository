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

### Diagnosis
- The global waterline is $Y = -2.0$, which lies inside the vertical voxel slice $[-4.0, 0.0]$.
- The log crossing riverbed was specified at $Y = -3.8$.
- Because $-3.8 \in [-4.0, 0.0]$, voxel slice $[-4.0, 0.0]$ is claimed by the ground surface as `Mud`.
- A voxel in Roblox Terrain can contain only **one** material and **one** occupancy value.
- The voxel slice above ($[0.0, 4.0]$) has bottom elevation $0.0$, which is already above the water level of $-2.0$, and is therefore filled with `Air`.
- Result: **Zero voxels of Water can be written when the bed is at $-3.8$ and the waterline is at $-2.0$.**

### Options & Trade-Offs

| Option | Approach | Trade-offs | Recommendation |
| :--- | :--- | :--- | :--- |
| **Option A: Voxel Boundary Snap** | Snap crossing bed to $Y = -4.0$ (or $-4.2$). Slice $[-8, -4]$ becomes solid `Mud`. Slice $[-4, 0]$ becomes `Water` (occupancy $0.5$). | Physical surface of bed sits at $\approx -4.0$ and water sits at $-2.0$. Wade depth is exactly $2.0$ studs ($\le 2.0$ limit). | **Recommended.** Clean, native Roblox engine solution with zero external parts or shader hacks. |
| **Option B: Raise Global Waterline** | Move global waterline to $Y = 0.0$ and bed to $Y = -2.0$. | Requires raising the entire valley floor, bridges, and village to prevent flooding. Extensive changes to world spec. | Not recommended. |
| **Option C: Invisible Water Part** | Place a transparent part with CustomPhysicsProperties at the crossing to emulate buoyancy. | Bypasses terrain water mesher, requires manual prop management, and disables native water particle/ripple effects. | Not recommended. |

### Implementation Recommendation
Adopt **Option A**: Snap the bed along the log crossing corridor shallows to $Y = -4.0$ (or $-4.2$). Slice $[-4, 0]$ will be assigned `Water` with $50\%$ occupancy, providing continuous, natural terrain water with an exact wade depth of $1.8\text{--}2.0$ studs.

---

## 4. Road Bridge Exclusion & River Channel Protection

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

### Diagnosis
- The river channel carving currently uses fixed transition boundaries:
  - Bed: $\text{riverDist} \le 11$ studs ($Y = -6.0$).
  - Bank blend: $\text{riverDist} \in [11, 18]$ studs ($\Delta \text{dist} = 7$ studs).
- At the map boundaries ($X \to \pm 1500$), the surrounding terrain height $h_{\text{ground}}$ rises to $+220$ studs on the outer skirt.
- Forcing a vertical rise of $\Delta Y = 220 - (-6) = 226$ studs across a horizontal distance of only $7$ studs creates an $88^\circ$ vertical slot canyon.
- On a 4-stud voxel grid, this vertical drop pinches the water surface width down to 16 studs, triggering width warnings.

### Fix Strategy: Dynamic Slope-Limited Bank Width
1. Evaluate the surrounding ground height $h_{\text{ground}}(x, z)$ before applying the river carve.
2. Determine the vertical bank rise: $\Delta Y = \max(0, h_{\text{ground}} - \text{bedY})$.
3. Dynamically scale the bank blend width to enforce a maximum slope angle $\theta_{\text{max}}$:
   $$\text{bankMargin} = \max\left(14, \frac{\Delta Y}{\tan(\theta_{\text{max}})}\right)$$
   - At the map boundaries ($\Delta Y \approx 200$), setting $\theta_{\text{max}} \le 30^\circ$ ($\tan 30^\circ \approx 0.577$) expands the bank transition to $\approx 350$ studs, turning the sheer canyon into a majestic, passable mountain valley gorge.
   - At the waterline ($Y = -2.0$), the bed width is preserved at $11$ studs radius ($\approx 22\text{--}24$ studs width), ensuring water width consistently verifies between $20$ and $28$ studs everywhere.

---

## 6. Gentler River Bank Profile in the Valley

### Diagnosis
- In the central valley, the valley floor sits at $Y \approx 1.5\text{--}2.0$ studs, and the river bed sits at $Y = -6.0$ studs ($\Delta Y = 7.5\text{--}8.0$ studs).
- Over the current $7$-stud transition ($11$ to $18$ studs), the average slope is $\arctan(7.5 / 7) \approx 47^\circ$, with smoothstep peak slope of $\approx 58^\circ$.
- Because `getMaterial` assigns `Rock` to any slope $> 30^\circ$ and `Slate` to slopes $> 50^\circ$, the entire river course is rendered as bare rock cliffs.

### Fix Strategy
1. In the central valley ($|x| < 900$, $|z| < 700$), target a gentle bank slope $\theta \le 20^\circ$ ($\tan 20^\circ \approx 0.364$).
2. For $\Delta Y \approx 7.5$ studs, the required bank transition width is:
   $$\Delta \text{dist} = \frac{7.5}{\tan 20^\circ} \approx 20.6 \text{ studs}$$
3. Set the bank transition from $\text{riverDist} = 11$ to $\text{riverDist} \approx 32$ studs.
4. **Visual Result:**
   - Because the slope angle stays well below $30^\circ$, `getMaterial` will naturally apply `Mud` and damp `Ground` along the banks.
   - Rock and Slate will appear only on true high-relief cliffs and mountain skirts, eliminating the unintended sheer rock walls through the meadow.

---

## 7. Next Steps & Execution Sequence

1. **Run Calibration Routine:**
   Execute in Studio Command Bar:
   ```luau
   require(game.ServerScriptService.tools.TerrainGen).Calibrate()
   ```
   Collect empirical data from Output for Tests A, B, and C.
2. **Implement Terrain Shape Fixes (Subsequent Task):**
   - Apply vertical offset calibration to voxel writing.
   - Snap log crossing shallows bed to $Y = -4.0$ for continuous water.
   - Widen bridge exclusion to eliminate rock fins.
   - Implement dynamic slope-limited riverbank width ($\le 30^\circ$ at skirts, $\le 20^\circ$ in valley).
   - Re-run `TerrainGen.Generate()` and verify 0 warnings across all verification checks.
