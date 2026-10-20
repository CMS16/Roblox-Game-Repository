# Chapter 2 World Specification: Misty Forest Valley at Dusk

This document defines the canonical geographic layout, dimensions, elevations, corridor alignments, and environmental parameters for Chapter 2. All world-generation tools, visual assets, props, and gameplay scripts refer to this coordinate space.

> [!WARNING]
> Running or re-running `TerrainGen.Generate()` in Studio edit mode clears and procedurally regenerates the entire terrain bounding volume ($X \in [-1500, 1500]$, $Z \in [-1200, 1200]$, $Y \in [-40, 220]$). Any manual sculpting or hand edits made to Roblox Terrain within this volume will be overwritten.

---

## 1. Coordinate System & Conventions
- **Units:** Studs (1 stud $\approx 0.28$ meters).
- **Axes:**
  - $+X$ = East
  - $-X$ = West
  - $+Z$ = South
  - $-Z$ = North
  - $+Y$ = Up
- **Origin $(0, 0, 0)$:** Village centre.

---

## 2. Layout Specification

### Terrain Bounds & Outer Skirt
- **Bounds:** $X \in [-1500, 1500]$, $Z \in [-1200, 1200]$, $Y \in [-40, 220]$.
- **Playable Core:** Approximately $1800 \times 1400$ studs ($X \in [-900, 900]$, $Z \in [-700, 700]$).
- **Outer Skirt:** Beyond the playable core, the terrain rises to $Y = +220$ at the outer boundaries as distant, impassable mountains.

### Valley Floor & Open Forest Relief
- **Valley Floor:** Base elevation $Y \approx 1.5$ to $2.0$ studs along river corridor.
- **Rolling Hills:** Open forest terrain features natural mid-frequency undulations:
  - Wavelength: approximately $200$ to $350$ studs (nominal $280$ studs).
  - Amplitude: approximately $12$ to $25$ studs (nominal $18$ studs).
  - Masking: Scaled to zero on flat zones (Village plateau, Halt terrace, Station plateau) and faded out along corridors to strictly preserve corridor gradient limits.
- **Knolls:** Isolated, scenic rounded knolls across open areas:
  - *North Knoll:* $(-350, -320)$, height $+16$ studs, radius $90$ studs.
  - *South Knoll:* $(300, 280)$, height $+20$ studs, radius $110$ studs.
  - *West Meadow Knoll:* $(-850, 150)$, height $+18$ studs, radius $100$ studs.
  - *East Ridge Knoll:* $(550, -250)$, height $+22$ studs, radius $95$ studs.
- **Shallow Gully System:** A natural drainage ravine starting on the north slopes near $(250, -450)$ and winding south down to the river at $(100, -100)$ (depth $\approx 4.5$ studs, width $\approx 14$ studs).
- **South Fields:** Open, gently rolling meadow terrain at $Y \approx +5$, centered around $(0, 400)$.

### Village Plateau
- **Centre:** $(0, 60)$.
- **Elevation:** Flat at $Y = 0$.
- **Radius:** Approximately $220$ studs of flat terrain.
- **Blending:** Blends smoothly into the surrounding valley over $120$ studs (outer radius $\approx 340$ studs).

### River & Log Crossing
- **Alignment:** Runs west-to-east continuously across the entire map width along key control points:
  - $(-1500, -70)$
  - $(-1400, -70)$
  - $(-520, -90)$ (log crossing)
  - $(-250, -110)$ (road bridge crossing)
  - $(100, -100)$
  - $(600, -150)$
  - $(1400, -110)$
  - $(1500, -110)$
- **Dimensions:** Width approximately $24$ studs (acceptable range $18$ to $32$ studs).
- **Elevations:**
  - River bed: $Y = -6$ studs.
  - Water surface: $Y = -2$ studs.
  - Normal water depth: $4$ studs.
- **Log Crossing Shallows:** Near $(-520, -90)$, the river bed rises so the water depth is at most $2$ studs deep (wadeable, nominal $1.8$ studs depth at bed $Y = -3.8$) across a $30$-stud stretch ($X \in [-535, -505]$).
- **Banks:** Flanked by muddy banks blending up into the valley floor.

### Ridges & High Grounds
- **North Ridge:** Rises to $Y \approx +120$ around $Z = -900$. Dense forest covers its lower slopes.
- **NW Rail Ridge:** Peaks at $Y \approx +95$ around $(-1300, -900)$.
- **South Ridge:** Rises to $Y \approx +90$ around $Z = +1000$.
- **East Hill & Station Plateau:**
  - East Hill peak at $Y \approx +70$ around $(760, 40)$.
  - Station Plateau: flat area of approximately $140 \times 140$ studs at $Y = +55$ for the train station.

### Corridors & Pathways
- **Rail Corridor:**
  - Width: Approximately $14$ studs wide graded bed (`Ground` material).
  - Waypoints: $(-1300, -900, Y95) \to (-1050, -780, Y80) \to (-850, -620, Y62) \to (-700, -480, Y45) \to \text{Blackpine Halt } (-620, -420, Y38)$.
  - Gradient: Approximately $4\%$ to $7\%$ (slope $< 5^\circ$, well within the $12^\circ$ maximum limit).
- **Blackpine Halt Terrace:**
  - Centre: $(-620, -420)$.
  - Elevation: Flat at $Y = +38$.
  - Dimensions: $90 \times 50$ studs, blended cleanly into the surrounding hillside.
- **Trail Corridor:**
  - Width: Approximately $5$ studs wide (`Ground` material).
  - Alignment: Blackpine Halt $(-620, -420, Y38) \to (-560, -300) \to (-520, -90 \text{ log crossing}) \to (-380, -20) \to (-120, 30) \to \text{Village NW edge } (-80, 50, Y0)$.
  - Maximum Slope: Strict limit of $20^\circ$.
- **Road Corridor:**
  - Width: Approximately $14$ studs wide (`Ground` material).
  - Alignment: Blackpine Halt $(-620, -420, Y38) \to (-300, -420) \to (-250, -250) \to (-250, -125 \text{ north abutment}) \to (-250, -95 \text{ south abutment}) \to (-100, 0) \to \text{Village centre } (0, 60, Y0)$.
  - Bridge Crossing: Road bridge deck crosses at elevation $Y = +3$ over the river channel at $(-250, -110)$.
  - Maximum Slope: Strict limit of $12^\circ$.
- **East Road Corridor:**
  - Width: Approximately $14$ studs wide (`Ground` material).
  - Alignment: Village east edge $(80, 50, Y0) \to (300, 20) \to (500, 30) \to \text{Station Plateau } (760, 40, Y55)$.
  - Maximum Slope: Strict limit of $12^\circ$.

### Distant Non-Playable POIs
- **Hamlet Terrace:** Terrace at $(-1100, 700)$ at $Y = +30$.
- **Power Line Corridor:** Visual corridor from $(-1400, 700)$ to $(1300, 300)$ (not terrain).

### Slope Limits & Material Palette
- **Slope Constraints:**
  - Corridors: Trail $< 20^\circ$; Road, East Road, Rail $< 12^\circ$.
  - Off-path traversable slopes: Up to $30^\circ$.
  - Rock Outcrops: Slopes exceeding $30^\circ$.
  - Cliffs: $> 50^\circ$ (`Slate`, primarily along North and South ridges).
- **Muted Material Colour Palette:**
  - `LeafyGrass`: Color3.fromRGB(86, 112, 84) (main forest floor cover).
  - `Grass`: Color3.fromRGB(92, 116, 82).
  - `Ground`: Color3.fromRGB(104, 90, 74) (corridors, plateaus, trodden forest patches).
  - `Mud`: Color3.fromRGB(74, 62, 52) (riverbed, banks, damp forest soil, gully).
  - `Rock`: Color3.fromRGB(98, 100, 104) (slopes $> 30^\circ$).
  - `Slate`: Color3.fromRGB(74, 78, 86) (steep cliffs $> 50^\circ$).
- **Water Visual Properties:**
  - `WaterColor`: Color3.fromRGB(58, 88, 110)
  - `WaterTransparency`: $0.75$
  - `WaterReflectance`: $0.15$
  - `WaterWaveSize`: $0.1$
  - `WaterWaveSpeed`: $8$

---

## 3. Lighting Environment (Dusk Profile)
- **ClockTime:** $17.4$ (~5:24 PM, sun low over west ridge, long amber shadows).
- **Brightness:** $1.6$.
- **ExposureCompensation:** $+0.1$.
- **Ambient:** Color3.fromRGB(46, 52, 68).
- **OutdoorAmbient:** Color3.fromRGB(80, 88, 108).
- **ColorShift_Top:** Color3.fromRGB(255, 170, 110).
- **Atmosphere:** Density $0.38$, Offset $0.22$, Color (150, 162, 178), Decay (96, 88, 112), Glare $0.15$, Haze $1.6$.
- **ColorCorrection:** Saturation $-0.12$, Contrast $0.10$, TintColor (236, 236, 255).
- **Bloom:** Intensity $0.35$, Size $20.0$, Threshold $1.1$.
- **SunRays:** Intensity $0.05$, Spread $0.6$.

## 3. Lighting Environment (Dusk Profile)
- **ClockTime:** $17.4$ (~5:24 PM, sun low over west ridge, long amber shadows).
- **Brightness:** $1.6$.
- **ExposureCompensation:** $+0.1$.
- **Ambient:** Color3.fromRGB(46, 52, 68).
- **OutdoorAmbient:** Color3.fromRGB(80, 88, 108).
- **ColorShift_Top:** Color3.fromRGB(255, 170, 110).
- **Atmosphere:** Density $0.38$, Offset $0.22$, Color (150, 162, 178), Decay (96, 88, 112), Glare $0.15$, Haze $1.6$.
- **ColorCorrection:** Saturation $-0.12$, Contrast $0.10$, TintColor (236, 236, 255).
- **Bloom:** Intensity $0.35$, Size $20.0$, Threshold $1.1$.
- **SunRays:** Intensity $0.05$, Spread $0.6$.

