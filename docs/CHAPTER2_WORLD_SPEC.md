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
- **Physical Voxel Grid & Offset Compensation:**
  - Roblox Smooth Terrain voxels have physical boundaries at ..., $-6, -2, 2, 6, ...$ ($4k + 2$).
  - Measured surface elevation is design height $+2.0$ studs everywhere when uncompensated.
  - Procedural generation applies `gridShift = { x = 0.0, y = 2.0, z = 0.0 }` in the voxel layer: solid occupancy for voxel $[a, a+4]$ is computed from $(h - 2.0)$ and water occupancy from $(w - 2.0)$, aligning the physical collision hull exactly with canonical design elevations (Village $Y = 0$, Halt $Y = 38$, Station $Y = 55$) while preserving design coordinates in analytical math.
  - Measured horizontal offsets (river water delta $+0.1$, road delta $0.0$) are $< 0.75$ studs, so $X$ and $Z$ shifts are $0.0$.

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

### River, Ford & Two-Stage Bank Profile
- **Alignment:** Runs west-to-east continuously across the entire map width along key control points:
  - $(-1500, -70)$
  - $(-1400, -70)$
  - $(-520, -90)$ (log crossing ford)
  - $(-250, -110)$ (road bridge crossing)
  - $(100, -100)$
  - $(600, -150)$
  - $(1400, -110)$
  - $(1500, -110)$
- **Dimensions:** Waterline width approximately $24.6$ studs (acceptable range $18$ to $32$ studs).
- **Elevations:**
  - River bed: $Y = -6$ studs (constant along entire river length, including ford).
  - Standard water surface: $Y = -2$ studs.
  - Standard water depth: $4$ studs.
- **Log Crossing Ford (|x + 520| <= 15, riverDist <= 24):**
  - River bed is maintained at $Y = -6.0$ studs.
  - Water surface elevation drops to $Y = -4.0$ studs in the ford zone (written as water occupancy $0.5$ in voxel $[-8, -4]$ above the solid bed in voxel $[-12, -8]$).
  - Physical wade depth: Exactly $-4.0 - (-6.0) = 2.0$ studs (wadeable $\le 2.0$).
  - Voxel Independence: Placing water in $[-8, -4]$ and bed in $[-12, -8]$ eliminates single-material voxel competition, guaranteeing $0$ river gaps.
  - Visual Trade-off: Produces a 2-stud water step at $X = -535$ and $X = -505$. Fallback if visually unacceptable is uniform full-depth river (bed $-6$, water $-2$, depth $4$) with overhead log bridge crossing.
- **Two-Stage River Bank Profile:**
  - *Stage (a) Bed to Waterline Margin:* River bed $Y = -6.0$ extends to $riverDist = 11$, rising via smoothstep to $Y = -1.0$ at $riverDist = 13$. Waterline ($Y = -2.0$) sits at $riverDist \approx 12.3$, guaranteeing a river width of $\approx 24.6$ studs.
  - *Stage (b) Slope-Limited Rise:* From $riverDist = 13$ to bank edge, smoothstep rises to surrounding ground with bank width dynamically computed from $\Delta Y = \text{ground} - (-1.0)$:
    $$\text{bankWidth} = \text{clamp}\left(\frac{\Delta Y}{\tan \theta_{\text{target}}} \times 1.5, 12, 160\right)$$
    Target slopes: $\le 20^\circ$ in the open valley, $\le 35^\circ$ at mountain passes.
  - *Skirt Taper at Map Boundaries:* For $riverDist < 250$ studs, outer mountain skirts taper from $Y = 220$ down to $Y = 25$ at the river exits, completely eliminating slot canyons.
- **Bank Materials:** `Mud` near the water ($riverDist \le 16$, height $< 2.0$), blending gently into `LeafyGrass` on the gentle slopes. Because bank slopes are $\le 28^\circ$, rock outcrop rules ($> 30^\circ$) do not trigger on riverbanks.

### Corridor River Protection Rule
- Inside the active river channel ($riverDist < 24$ studs), all corridor blends (rail, road, east road, trail) are suppressed.
- Eliminates rock fins across the river channel at the road bridge $(-250, -110)$ and removes road abutment gradient violations without needing narrow bridge exclusion boxes.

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
- **LightingStyle:** `Enum.LightingStyle.Realistic` (`ShadowSoftness = 0.2`).
- **Atmosphere:** Density $0.38$, Offset $0.25$, Color `#6E6C85` (110, 108, 133), Decay `#46395F` (70, 57, 95), Glare $0.0$, Haze $2.2$.
- **ColorCorrection:** Saturation $-0.20$, Contrast $0.12$, TintColor (236, 236, 255).
- **Bloom:** Intensity $0.35$, Size $24.0$, Threshold $1.1$.
- **SunRays:** Intensity $0.03$, Spread $0.5$.
- **Sky:** `CelestialBodiesShown = true`, `StarCount = 3000`, `MoonAngularSize = 11.0`, `SunAngularSize = 11.0`.
- **DepthOfField:** `NearIntensity = 0.0`, `FarIntensity = 0.15`, `FocusDistance = 60.0`, `InFocusRadius = 45.0`.

---

## 4. Studio Generation & Testing Commands
- **Self-Test (Dry Run only, zero terrain modified):**
  ```luau
  require(game.ServerScriptService.tools.TerrainGen).SelfTest()
  ```
- **Procedural Terrain Generation (Studio Edit Mode only):**
  ```luau
  require(game.ServerScriptService.tools.TerrainGen).Generate()
  ```
  *Features an automatic pre-clear dry run guard and ChangeHistoryService atomic undo rollback on error.*

---

## 5. Forest, Vegetation & Atmosphere Specification

### Technical Budgets & Geometry Rules
- **Total Part Budget:** Max 110,000 parts for all procedural vegetation.
- **Tier A Models (within 180 studs of playable lines):** At most 14 parts per model (`SpruceTall`: 14, `SpruceMid`: 10, `SpruceSmall`: 9, `Pine`: 14, `Birch`: 10, `DeadSnag`: 5).
- **Tier B Models (`FarSpruce`, 180 to 520 studs and ridge lines):** Strictly at most 4 parts per model (single canopy tier of crossed wedges, no separate trunk, `CastShadow = false`).
- **Trunk Geometry & Materials:**
  - Built strictly from vertical cylinder parts (`Shape = Enum.PartType.Cylinder` rotated 90° around Z so cylinder axis is vertical).
  - Material: `Enum.Material.Concrete` (zero brick or wood plank procedural patterns).
  - Palette: Dark brown-grey `#36302A` (`PALETTE.TrunkDark`). Birch bark `#D5D3CA` (`PALETTE.BirchBark`). Dead snag `#5C5852` (`PALETTE.DeadWood`).
  - Tapered with two stacked cylinders (thick lower, thin upper) on tall trees.
- **Foliage Cone Geometry (Crossed Triangular Prisms):**
  - Built strictly from native `WedgePart` primitives (zero `SpecialMesh` or `MeshPart` dependencies).
  - Method: 2 crossed triangular prisms per tier (2 WedgeParts per prism = 4 wedges per tier).
  - Geometry: Two back-to-back WedgeParts meet at a central vertical ridge to form a symmetrical gabled triangular prism. Crossing two identical prisms at 90° around Y forms an 8-pointed star volume with sharp downward-sloping hips and triangular silhouettes from all 360° viewpoints.
  - Alternating yaw: Consecutive tiers alternate yaw by 45° to provide an organic, non-uniform conifer silhouette.
  - Material: `Enum.Material.SmoothPlastic` (matte finish, zero noisy procedural tiling).
  - Foliage height coverage: At least 60% of total model height on foliage-bearing species.
- **Auto-Thinning Priority:** If `DryRun` exceeds technical limits, thin Tier B first to preserve foreground density along playable lines, then reduce Tier A radius if necessary.

### Known Roblox Limits
- **`Lighting.LightingStyle`:** Cannot be set by Lua scripts at runtime (requires `PluginOrOpenCloud` capability). Normal runtime code paths omit this property; developers must set `LightingStyle = Realistic` manually in Studio's Properties window.
- **`Terrain.Decoration`:** Not scriptable via Lua scripts at runtime (read-only/elevated security). Must be toggled manually in Studio's Terrain properties.
- **`SpecialMesh` Legacy Shapes:** Legacy procedural shapes (such as `MeshType.Pyramid`) fail to render reliably across modern Studio builds; all procedural assets must use standard primitive `Part` and `WedgePart` geometry.

### Studio Generation, Preview & Testing Commands
All commands run from the Roblox Studio Command Bar in edit mode.

- **Preview Dusk Lighting Profile:**
  ```luau
  require(game.ReplicatedStorage.Shared.LightingProfiles).Preview("Dusk")
  ```
  *(To restore default menu lighting: `require(game.ReplicatedStorage.Shared.LightingProfiles).Apply("Menu")`)*

- **Asset Library Tree Preview (Spawns row of 7 templates 60 studs ahead of camera):**
  ```luau
  require(game.ServerScriptService.tools.AssetLibrary).Preview()
  ```

- **Clear Tree Preview (Removes only `Workspace.World.Generated.TreePreview`):**
  ```luau
  require(game.ServerScriptService.tools.AssetLibrary).ClearPreview()
  ```

- **Asset Library Validation (Geometry, materials, budgets, and coverage):**
  ```luau
  require(game.ServerScriptService.tools.AssetLibrary:Clone()).SelfTest()
  ```

- **Asset Library Mesh Report (Verifies ServerStorage.TreeAssets imported meshes):**
  ```luau
  require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()
  ```

- **Forest Dry Run (Simulation & Budgets only, zero workspace changes):**
  ```luau
  require(game.ServerScriptService.tools.ForestGen:Clone()).DryRun()
  ```

- **Forest Self-Test:**
  ```luau
  require(game.ServerScriptService.tools.ForestGen:Clone()).SelfTest()
  ```

- **Procedural Forest Generation (Studio Edit Mode only):**
  ```luau
  require(game.ServerScriptService.tools.ForestGen:Clone()).Generate()
  ```
  *Generates into `Workspace.World.Generated.Forest` organized by 240-stud spatial tiles (`Tile_X_Z`), tagged with CollectionService `GeneratedForest`, and protected with ChangeHistoryService atomic undo recording.*

- **Clear Generated Forest:**
  ```luau
  require(game.ServerScriptService.tools.ForestGen:Clone()).Clear()
  ```
  *Removes `Workspace.World.Generated.Forest` while strictly preserving `Workspace.World.Authored`.*

