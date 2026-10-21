# Chapter 2 – Art Direction

One line: **cold dusk, wet conifer forest, rusting infrastructure slowly being reclaimed by green. Quiet, lived-in, slightly wrong.**
Light is the storyteller: mostly dim and cool, with one small warm light as the destination in any view.

## 1. Reference breakdown (numbers = order of the 13 inspiration images)

| # | What it is | Take from it | Where in Chapter 2 |
|---|-----------|--------------|--------------------|
| 1 | Tall smiling figure on a gravel forest road at dusk, headlights, broken fence | HERO reference. Violet dusk sky, near-black conifer walls, pale gravel road, broken post-and-rail fence, one white light on the ground | Road and trail approaches, first walk from the halt |
| 12 | Orange locomotive, gravel ballast, mist, conifers | Trees right up to the track, ballast + sleepers, mist bands in mid-distance, one warm orange accent | Rail line, train arrival, halt |
| 13 | Log train in foggy conifer valley (aerial) | Fog sitting in the valley below the ridge, dense dark spruce, logs on wagons | Sawmill spur, rail overview, menu camera vantage |
| 7 | Collapsed road, abandoned houses, blue tarps, power poles, landslide, fallen log | Best match for the village. Leaning poles, tarp patches, sinkhole or landslide scar, fallen log, lush overgrown grass | Village |
| 9 | Overgrown street, mossy buildings, fire escapes, bus wreck, god rays | Grass reclaiming the road centre, rusted bus wreck, one shaft of light through trees | Village main street |
| 11 | Stream bridge, stone retaining walls, rusty girder, vine railings, golden grass | Stone-faced banks, rust-red bridge edge, vines on wires and rails, golden grass accent patches | River, road bridge, log crossing |
| 2 | Toppled rusted containers in tall grass, stormy teal sky | Rust + faded teal pairing, containers half sunk in dry grass | Station yard (760,40) |
| 10 | Container yard in fog, sodium floodlights | Warm light cones in fog, wet concrete apron | Station at night, floodlight rigs |
| 4 | Grey fog, dead trees, tower | Fog layering for depth, bare snags | Map edges, near the mast |
| 6 | Creature crouched in snowy forest at night, lone bench | Unlit forest wall, one mundane prop in the dark | Creature mood, tree line darkness |
| 3, 5, 8 | Saturated overgrown city, blue industrial pump hall, anomalous corridor with floating chairs | NOT for Chapter 2 surface. Keep for later chapters (compound interiors, anomalies) | Later |

Do NOT copy image 3's saturated pinks/reds. Foliage stays dark and desaturated.

## 2. Palette (starting values, tune by eye)

- Sky: top #2B2A4A (indigo) to horizon #7A5C7A (mauve), faint warm glow #A8806E at the sun side
- Fog / atmosphere: #6E6C85 violet-grey
- Foliage: spruce dark #1F2A22, mid #2F4030, lit edge #5C7040; undergrowth olive #4A5A2E
- Accent grass (sparingly, image 11): dry gold #A58A3A
- Ground: gravel #8C8A84, wet mud #3E352B, leaf litter #4B3A28
- Man-made: rust #8A4A2B, faded teal paint #3E6B6A, faded red #7A3028, tarp blue #2F5C8A
- Lights: sodium #FFB067, headlight #F4F1E4, (later chapters only) teal fluorescent #9FE0D0

Rule of thumb for any view: ~70% desaturated cool, ~25% mid greens/browns, ~5% warm light or rust accent.
No pure black (min ~#0B0D12), no pure white except light sources, no neon.

## 3. Composition rules

1. Depth: at least 3 readable layers (near dark trunks, mid forest, far ridge in fog).
2. Leading lines: roads, rails, fences and wires point at the destination light.
3. Trees frame the corridors: roads read as tree-lined tunnels (images 1, 12).
4. One warm light per view as the destination.
5. Silhouette first: every landmark must read as a shape against the dusk sky.
6. Fog is thicker in low ground (river valley), thinner on ridges.

## 4. Vegetation

- ~75% spruce (three sizes), ~15% pine, ~5% birch (pale trunks, image 6), ~5% dead snags (near mast and map edges)
- Variation: scale 0.7 to 1.5, random yaw, tilt up to 3 degrees, base sunk about 0.4 studs
- Undergrowth (later pass): fern and bush clusters near corridors, tall dry-grass patches in clearings

## 5. Technical budgets

- Tier A tree (near playable lines): at most 8 parts. Tier B far tree: at most 2 parts.
- Total generated forest at most about 90,000 parts. Foliage: Anchored, CanCollide false, CanQuery false, CanTouch false.
- Everything generated lives under Workspace.World.Generated.* and is wipeable. Workspace.World.Authored is hand-made and never touched by tools.
- Templates are swappable: AssetLibrary.Get(name) returns a Model with the PrimaryPart at the base centre, so Toolbox or mesh assets can replace primitives without touching placement code.

## 6. Build passes

1. Atmosphere + forest (lighting, AssetLibrary, ForestGen)
2. Corridors: ballast, sleepers, rails, road/trail surfacing, broken fences, utility poles with sagging wires
3. Landmark blockouts: halt, bridge, sawmill, village buildings, station yard + containers, radio mast
4. Set dressing: wrecks, tarps, logs, debris, signs, sodium lamps, grass and fern clusters
5. Atmosphere FX: fog banks, light shafts, dust/moth particles, wind, ambient audio zones
6. Hand pass in Studio (swap in better meshes, paint terrain, tune lighting)

## 7. Reference screenshot points (CFrames at ~6 studs above terrain)

To align camera in Studio Command Bar:
`workspace.CurrentCamera.CFrame = <CFrame>`

1. **Halt platform looking down the rail:**
   `CFrame.lookAt(Vector3.new(-620, 44.0, -420), Vector3.new(-700, 50.0, -480))`
2. **Village main street:**
   `CFrame.lookAt(Vector3.new(-40, 6.4, 35), Vector3.new(20, 6.4, 65))`
3. **River at the road bridge:**
   `CFrame.lookAt(Vector3.new(-275, 5.6, -125), Vector3.new(-250, 4.0, -110))`
4. **Road at dusk, heading toward the village:**
   `CFrame.lookAt(Vector3.new(-250, 20.0, -230), Vector3.new(-250, 10.0, -150))`
5. **Ridge overlook over the valley (menu camera candidate):**
   `CFrame.lookAt(Vector3.new(-300, 119.4, -850), Vector3.new(0, 20.0, 60))`
6. **Station approach:**
   `CFrame.lookAt(Vector3.new(660, 52.2, 36), Vector3.new(760, 56.0, 40))`
