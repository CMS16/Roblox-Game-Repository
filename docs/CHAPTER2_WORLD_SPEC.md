# Chapter 2 World Specification: Misty Forest Valley at Dusk

This document defines the canonical geographic layout, dimensions, elevations, corridor alignments, and environmental parameters for Chapter 2. All world-generation tools, visual assets, props, and gameplay scripts refer to this coordinate space.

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

### Valley Floor & South Fields
- **Valley Floor:** Base elevation $Y \approx 0$, modulated with gentle natural noise of $\pm 6$ studs.
- **South Fields:** Open, gently rolling meadow terrain at $Y \approx +5$, centered around $(0, 400)$.

### Village Plateau
- **Centre:** $(0, 60)$.
- **Elevation:** Flat at $Y = 0$.
- **Radius:** Approximately $220$ studs of flat terrain.
- **Blending:** Blends smoothly into the surrounding valley over $120$ studs (outer radius $\approx 340$ studs).

### River & Log Crossing
- **Alignment:** Runs west-to-east along key control points:
  - $(-1400, -70)$
  - $(-520, -90)$ (log crossing)
  - $(-250, -110)$ (road bridge crossing)
  - $(100, -100)$
  - $(600, -150)$
  - $(1400, -110)$
- **Dimensions:** Width approximately $24$ studs.
- **Elevations:**
  - River bed: $Y = -6$ studs.
  - Water surface: $Y = -2$ studs.
  - Normal water depth: $4$ studs.
- **Log Crossing Shallows:** Near $(-520, -90)$, the river bed rises so the water depth is at most $2$ studs deep (wadeable) across a $30$-stud stretch ($X \in [-535, -505]$).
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
  - Alignment: Blackpine Halt $(-620, -420, Y38) \to (-300, -420) \to (-250, -250) \to (-250, -110 \text{ bridge point}) \to (-100, 0) \to \text{Village centre } (0, 60, Y0)$.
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
  - Off-path traversable slopes: Up to $35^\circ$.
  - Cliffs: $> 35^\circ$ (primarily along North and South ridges).
- **Materials:**
  - `LeafyGrass`: Base forest ground cover throughout the valley.
  - `Ground`: All corridors, plateaus, terraces, and trodden pathways.
  - `Mud`: River bed and river banks.
  - `Water`: River channel up to $Y = -2$.
  - `Rock`: Slopes exceeding $35^\circ$.
  - `Slate`: Steep cliffs exceeding $50^\circ$.

