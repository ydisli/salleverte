# Salle Verte

![The grand salon, with the roulette table in the middle](docs/pictures/lobby.jpg)

A casino for the Mac and the iPad, written in Swift and Metal, in one house style, drawn to look like photographs of a real room. European roulette,
craps, sic bo and the Big Six wheel; blackjack, baccarat, Dragon Tiger and Casino War; six poker tables and no-limit
Texas Hold'em against five AI players; and twenty machines: five mechanical reel slots, seven video slots, seven poker
machines and keno. One casino floor and one wallet of **virtual credits** (no real money, nothing to buy).

| | |
|---|---|
| ![European roulette](docs/pictures/roulette.jpg) | ![Blackjack](docs/pictures/blackjack.jpg) |

![Coupe Rouge, one of the video slots](docs/pictures/coupe_rouge.jpg)

The source is open to read, build, change and share for **noncommercial purposes only**: see
[Licence and contributions](#licence-and-contributions).

The casino (tools/floor.py) is a run of salons in one style (green silk, mahogany, black marble, crystal), joined
by tall openings so each room looks into the next, at the scale of a real casino: tables about 5 m apart. The grand
salon (18 × 17 m, 5.6 m coffered ceiling) has roulette, craps, sic bo and the Big Six wheel; the salon des cartes on
its left (18 × 17 m) has blackjack, baccarat, Dragon Tiger and Casino War among nine card tables; the salon privé
behind it (18 × 14 m) has the six poker games; the salle des machines on the right (24 × 33 m) holds hundreds of
machines in ten islands under chandeliers, every one of them a machine you can play; the foyer has the doors and the cashier
cage. The lobby has a view of each salon (`lobby`, `lobby_cards`, `lobby_poker`, `lobby_machines`).

The furniture and fittings are modelled, not boxes (tools/furniture.py, previewed close up with
`Blender -b --factory-startup -P tools/lookdev.py -- out.png 48 chair|stools|banquette|all`):
- **Seats:** salon chairs with a crowned and piped leather seat, a channel-stitched back in an arched mahogany shell,
  tapered legs with brass sabots and stretchers. Bar and slot stools on turned brass pedestals with footrings. A
  button-tufted round banquette in the foyer.
- **Light fittings:** crystal chandeliers with two tiers of candle arms, bead festoons, a crystal basket and prisms.
  Turned brass pendant shades over the tables. Pleated silk wall sconces.
- **How they are built:** each piece is built once and placed as collection instances, so hundreds of seats cost one
  model's memory.

The walls have profiled mouldings: an ogee and cove cornice, a dado rail and skirting, mitred panel frames round
the silk, raised wainscot panels, and fluted pilasters with brass capitals. The marble columns are turned, fluted
and slightly tapered.

The trick: fake the expensive background, render the parts you touch for real.

| Layer | How it's made | Cost at runtime |
|---|---|---|
| Room, other tables, lamps, slot bank, felts and their printed layouts | Path-traced in Blender (Cycles) with real depth of field, saved as a 16-bit HDR **plate** per camera | one texture read |
| Reflections and ambient light on the wheel | 360° HDR **probe** rendered from the same Blender scene, pre-filtered on the GPU at startup | a few texture reads |
| Wheel, rotor, frets, diamonds, turret, ball, chips, cards, the win marker, slot reels and lever, the video slot and poker screens, dice and puck, the sic bo cage, the Big Six wheel and its leather flapper | **Live** Metal geometry, physically based materials (lacquered burl, brass, nickel), soft shadow from the key light | the real work |
| Lens | Depth of field computed with the same focal length / f-stop as the plate, glow, film colour curve, vignette, grain, slight chromatic aberration | post-processing |

Because the plate and the probe come from one scene with one calibrated key light, the live wheel
picks up the room's colour and reflections and sits in it without a seam.


## Run

```bash
./run.sh
```

Needs macOS 15+, Xcode (Swift 6) and an Apple-silicon Mac. The rendered plates are in the repository (`Assets/plates/`,
4.8 MB each), so a clone is about 230 MB and runs without Blender.
`./run.sh` builds and opens `build/Salle Verte.app`; `./run.sh --build` only builds it.

### On the iPad

The same game, with every table and machine, for iPads on iPadOS 18 or later (landscape). `./run.sh --ipad` builds it for the
simulator (needs `xcodegen`); `xcodegen --spec ios/project.yml` writes the Xcode project for a real one; choose your own team and
bundle identifier there.

- A finger down shows the bet it is on, it may slide to another, and lifting it places the chip. "Take off" turns taps into
  lifting bets. Levers are tapped or pulled down. A trackpad and a keyboard work as on the Mac.
- `Tablet.swift` holds the touch view and the fitting to the window, `GameView.swift` what a touch or click does, `Keys.swift`
  the keys. `UI.touch` picks the larger controls.
- The plates are 4 : 3, so one set serves both: a wide window sees less above and below. Chips that cannot trace rays shade the
  wheel from the probe alone, those that cannot read BC6H get the plates unpacked (`PlateDecoder.swift`), and the picture is drawn
  a little less finely when the chip cannot keep up. The simulator build is always silent.
- `ROULETTE_TABLET=1376x1032` shows the iPad's layout in the Mac's review pictures.

To render the plates (needs Blender 5.x in /Applications, about two and a half hours at 96 samples):

```bash
./run.sh --plates
```

`./run.sh --plates 96 wheel betting` renders only those views. It also regenerates every printed surface first: the felts
(`tools/gen_*`), the machines' reels, glasses, signs and screens and the Big Six face (drawn by the app itself,
`ROULETTE_EXPORT_ART`) and the chip faces (`ROULETTE_EXPORT_CHIPS`), and packs each plate for the graphics chip
(`tools/pack_plates.swift`, BC6H). Views are rendered one at a time: two Blender jobs at once can spoil each other's picture.

## Playing

The app opens at the **entrance**. **← →** change rooms, **↑ ↓** choose a game, **Return** sits down; choosing a machine walks up to
it. **Esc** comes back between rounds.

You start with 10,000 virtual credits, shared by every table and saved between sessions; when they
run out, an **Add 10,000 credits** button appears.

**?** at any game opens its card: how it is played, what it pays, its keys. **L** (or "Ledger") in the lobby shows rounds, stakes,
returns and the best round for every game. **⌘,** (or "Sound") sets how loud the tables and the room are. **⌃⌘F** is full screen.

### Roulette

- **Click** the layout to place the selected chip: on a number, on a line between two numbers
  (split), at a corner (four numbers), on the outer edge of a row (street) or between two rows
  (six line), on 0's borders (0 splits, trio, first four), or on any outside box. The cells your
  bet covers light up as you hover.
- **Right-click** takes your last chip off that spot. **1–6** pick the chip (1, 5, 25, 100, 500, 1K).
- **Space** spins. The camera moves to the wheel, then comes back for the result: the brass
  marker drops on the number, losing chips are raked off, winners get a payout stack beside them
  and are pushed back to you.
- **⌫** undo · **X** clear · **R** repeat last round's bets · **C** cycle cameras (layout / table /
  wheel).
- The **racetrack** between the layout and you takes the French call bets with one click, at the selected chip's value: a number
  with two neighbours each side (five chips), **Voisins** (nine), **Orphelins** (five), **Tiers** (six), **Zéro** (four). The
  numbers covered light up on the layout and on the track; undo takes the whole call back.

Table limit: 10,000 per spot. Payouts are the standard single-zero odds (35:1 straight, 17:1 split,
11:1 street/trio, 8:1 corner/first four, 5:1 six line, 2:1 dozens/columns, 1:1 even money). **La Partage**:
when zero comes up, even-money bets return half their stake (edge 1.35 % on those bets).

### Blackjack

You sit in the middle seat. **Click the circle** to stack chips (right-click takes the top one
back), then **Space** deals from the shoe. **H** hit · **S** stand · **D** double · **P** split ·
**I** / **N** insurance or not; the same choices are buttons in the corner. **T** shows the best play, worked out
for these rules (the tests check it against the expected values). The poker tables have the same key: Five Card Stud, Three Bets,
Riverboat Stud and the river at Dealer's Hold'em are counted out over every unseen card.

House rules, as printed on the felt: six decks with a cut card, dealer stands on all 17s, blackjack
pays 3 to 2 (odd halves rounded down), double on any first two cards and after splits, split up to
four hands, split aces get one card each, the dealer peeks under an ace or a ten, insurance pays
2 to 1, no surrender. Table limit 10,000.

Tests (roulette rules, payouts, layout hit-testing for every bet type, physics, the outcome planner hits every
number; blackjack totals, 3:2, soft 17, double, splits, split aces, insurance, peek, and a 40,000-hand
return check; the slot's exact return; craps line, come, odds, place, hardway and proposition pays,
exact house edges on pass and don't pass and a 400,000-roll check):

```bash
swift test
```

### Machines

The machine is the interface: click its own keys, its lever, its cards or its screen. Everything also has a key.

| Mechanical reels | | Return |
|---|---|---|
| Three Reel Classic | three 22-stop reels, up to three coins | 94.4 % |
| Silver Crown | 1950s, red and chrome; two coins light the crown jackpot | 96.2 % with two coins |
| Gilt Edge | a gilt lozenge doubles the win it completes, two of them four times | 94.9 % with three coins |
| Tricolore | sevens and bars in three colours | 94.7 % with three coins |
| The 1899 | the first three-reel machine, ten stops, one coin | 89.8 % |

| Video slots | |
|---|---|
| Midnight Sevens, Coupe Rouge, Valley of Kings, Klondike, Crown Jewels, Deep Water, Old Orchard | five reels, 10 to 25 lines, each with its own character (tripled free spins, stacked symbols, a spreading eye, doubling nuggets, lines both ways, …), 94.6 to 95.2 % |

| Poker machines | |
|---|---|
| Jacks or Better 9/6, Bonus Poker 8/5, Double Double Bonus 9/6, Deuces Wild, Joker Poker | five cards, one draw; **T** shows the best hold, worked out exactly |
| Three Hands | one deal, three draws |
| Five Card Drum | five drums of cards and a lever, as in 1890: pull, hold, pull again |

**Keno**: mark up to ten of eighty numbers, twenty balls (75 to 93 %).

Reels: **Space** or the lever, **1–5** coin value, **B** one more coin, **M** the most. Video slots: **Space**, **+ −** bet, **M** the most,
**P** pays, **A** 25 spins by themselves. Poker: **Space** deals and draws, **1–5** hold, **B** coins, **C** coin value. Every return is computed exactly in the tests.

A machine is one entry in `Assets/machines.json` (cabinet, finishes, keys, name) plus its rules in `SlotCore`, `VideoSlotCore` or
`VideoPokerCore`. `tools/cabinets.py` models the four kinds of cabinet, `tools/machine_cameras.py` places the cameras, and the
symbols are modelled and rendered one by one (`tools/symbols/`, one file a theme, on the shared set in `studio.py`).

### Craps

You stand at the side of the table; the right half of the layout is yours. **Click** a box to bet
the selected chip, **right-click** takes it down (where the rules allow), **Space** or **Roll**
throws the dice. The camera follows them to the far end, where they bounce off the rubber
pyramids, then comes back for the payout. The puck shows **OFF** on the come-out and **ON** on the point.

- Pass / Don't Pass on the come-out (bar 12), Come / Don't Come once a point is on; come bets
  travel to their number.
- Free odds: click the pass or don't pass line once a point is on, **shift-click** a number for the
  odds on your come bet there, or **O** / **Odds** to add a chip of odds behind everything. 3×, 4×,
  5× on 4/10, 5/9, 6/8, paid at true odds; lay odds up to 6×.
- Place 4, 5, 6, 8, 9, 10 (9:5, 7:5, 7:6) and hardways (hard 4/10 7:1, hard 6/8 9:1): off on the
  come-out, they stay up after a win. Field (2 pays double, 12 triple) and the one-roll bets: any
  seven 4:1, any craps 7:1, eleven 15:1, ace-deuce 15:1, aces and twelve 30:1.
- **X** takes every bet that may come down off the table. Table limit 10,000 per bet.

The roll is drawn first; then two 19 mm cubes are simulated as rigid bodies (felt, side walls, the
pyramids that kick them off at an angle, each other) until they settle flat, and the pips are put on
the cubes so the faces that end up on top show that roll. Throws that don't reach the pyramids or
end cocked are thrown again before anything is shown.

### Baccarat and Queen High

Half-moon tables like blackjack. **Click** a printed spot to bet (Player / Banker / Tie / pairs; Ante /
Play / Pair Plus), **Space** deals. Baccarat follows the punto banco drawing rules exactly, Banker pays
19:20; the bead road shows the last coups. Queen High: the dealer qualifies with queen high,
Ante Bonus and Pair Plus pay on their own tables.

### Dealer's Hold'em, Five Card Stud, Three Bets, Dragon Tiger, Casino War, Riverboat Stud

Six more half-moon tables, each with its own printed felt and lamp. Click a spot to bet, **Space** deals,
then the buttons (or their keys) decide.

- **Dealer's Hold'em**: Ante and Blind (equal), optional Trips. Raise 4× or 3× before the flop, 2× on
  the flop, 1× on the river, or check / fold. The dealer opens with a pair; Blind pays on a straight or better
  (royal 500:1 … straight 1:1), Trips on its own table (50 / 40 / 30 / 8 / 6 / 5 / 3).
- **Five Card Stud**: Ante, then call (2× ante) or fold after seeing one dealer card. The dealer qualifies with
  ace-king; the call pays 1:1 up to 100:1 for a royal.
- **Three Bets**: three equal bets; take back bet 1, then bet 2, as the two community cards turn. Pays on
  tens or better, 1:1 up to 1,000:1.
- **Dragon Tiger**: one card each side, highest wins (1:1). A tie pays 8:1 and costs Dragon / Tiger bets half;
  suited tie 50:1.
- **Casino War** (six decks, salon des cartes): one card each, aces high, even money. On a tie, go to war (raise an equal
  amount; three burns, a card each; equal or higher wins the raise and pushes the bet) or surrender half. The Tie
  bet pays 10:1.
- **Riverboat Stud** (salon privé): Ante, two cards, three community cards. Before each one bet 1×, 2× or 3× the ante
  or fold. Every bet is paid at the hand's odds: royal 500:1 … jacks or better 1:1, a pair of sixes to tens pushes.

### Texas Hold'em (no limit, against five AI players)

An oval poker table in the middle of the salon privé. **Sit down** buys in for 1,000 from your credits; standing up
(Esc between hands) puts what is in front of you back. Blinds 5 / 10, the button moves each hand. Your five
opponents (Marlowe, Vesper, Okafor, Lindqvist, Sato) each play their own style: they estimate their equity by
simulating the rest of the hand, weigh it against the pot odds, and bluff now and then. Full rules: min-raise,
all-ins that don't reopen the betting, side pots, split pots and odd chips. **F** fold, **C** / Space
check-call, **R** raise, **[ ]** size, **H** half pot, **P** pot, **A** all in.

### Sic Bo

Three dice in a brass cage on a cast-iron stand. **Click** the layout (52 bets: small / big, odd /
even, totals 4–17, doubles, triples, any triple, the 15 two-dice combinations, singles), **Space** or
**Crank cage** turns it; the dice tumble inside and settle showing the result. **S** / **B** small and
big, **D** doubles every bet, **R** repeats, **X** clears.

### Big Six Wheel

A 1.2 m money wheel with 54 segments, nickel pegs and a leather flapper that the pegs push aside
and snap past (each one clicks). Bet on 1, 2, 5, 10, 20 (paid that many to one), Joker or the Salle
Verte star (45 to 1); **Space** spins and the camera moves to the wheel until it stops.

## Wood textures

The veneers come from pictures in `Assets/textures/` (PNG or JPG, any square size, ideally 2048+), generated with Google Gemini:

| File | Used on |
|---|---|
| `burl_walnut` | bowl, ball track, wheel top and the spinning cone, all at one scale (must tile seamlessly) |
| `walnut_straight` | outer side band (grain running horizontally) |
| `walnut_straight_v` | chairs and machine cabinets in the plates (grain running vertically) |

They should be flat, evenly lit and matte; the renderer adds the lacquer, reflections and shadows.
A missing file falls back to the procedural wood. If both a `.png` and a `.jpg` exist, the PNG wins.

## How a spin works (outcome first, physics second)

1. `EuropeanRoulette.drawNumber` picks the result. This is the only source of truth.
2. `RouletteSpinPlanner` runs the deterministic ball simulation (`BallSimulation`: sphere against
   the exact wheel profile, 37 moving frets, 8 diamonds, gravity, drag, restitution, friction) in
   parallel with different launch speeds and angles until one lands in that pocket. About 10 ms.
3. The app plays that trajectory back. The animation is real physics *and* always agrees with the
   rules engine. The recorded impacts also drive the procedural sound (rolling rumble, fret
   ticks, diamond clacks).

Each salon also has its own procedural room sound (`RoomAmbience`): a low room tone, machine jingles
from across the floor, and chips clicking at other tables, in proportions that depend on the salon.
There are no voices, because the casino has no people. It runs through a large-hall reverb and glides
from one salon's mix to the next as the camera moves. `ROULETTE_AMBIENCE_WAV=path` writes a 48 s review
clip with 12 s per salon, and `ROULETTE_MUTE=1` silences it.

## Layout

```
Assets/            Shaders.metal, scene_spec.json (cameras, lights, layout placement shared with Blender), plates
Sources/RouletteCore   roulette rules, betting layout + bet board, wheel dimensions, ball physics, planner   (no rendering; unit-tested)
Sources/BlackjackCore  shoe, hands, the round state machine and its events                           (no rendering; unit-tested)
Sources/SlotCore       reel machines and drum poker: strips, pays                                           (no rendering; unit-tested)
Sources/CrapsCore      bets, limits, odds, the roll's settlement                                        (no rendering; unit-tested)
Sources/PokerCore      hand evaluator, Dealer's Hold'em, Five Card Stud, Three Bets, Casino War, Riverboat Stud, no-limit hold'em with side pots, the AI players
Sources/BaccaratCore (and Dragon Tiger), ThreeCardCore, SicBoCore, BigSixCore, VideoSlotCore, VideoPokerCore, KenoCore   the other games' rules and pays (unit-tested)
Sources/RouletteApp    Metal renderer, chips, cards, reels, dice, entrance, every game's flow, wallet, audio, SwiftUI shell
tools/             blender_scene.py (tables + plates + probe), floor.py (the rest of the casino floor), gen_layout / gen_bj_felt / gen_craps_felt / gen_card_felts (felt prints), cabinets.py and machine_cameras.py (the machines), symbols/ (slot symbols), icon.py, pack_plates.swift
```

## Look

What keeps it looking like a photograph, for whoever adds to it: nothing glows by itself except lamps and screens; metal that faces
the lamps is satin, only small parts are polished; one wood at one scale per piece; the camera stands still at the tables and
machines; reflections on the wheel are traced against its real shape with several rays a pixel.

### Snapshot mode (for reviews / CI)

```bash
ROULETTE_CAMERA=wheel ROULETTE_AUTOSPIN=1 ROULETTE_SNAP=/tmp/frame.png@5.3 .build/release/RouletteApp
```

`ROULETTE_DEMO=1` places a spread of bets (with a throwaway wallet, so your saved credits are not
touched). `ROULETTE_SNAP=path@p1.5` shoots 1.5 s after the payout starts. `ROULETTE_POINTER=x,y`
fixes the pointer (−1…1) to check hover highlights. `ROULETTE_CAMERA=<any camera in scene_spec.json>`
starts at that view; `ROULETTE_ENTER_AT=1` sits down at roulette from the entrance after a second.
`ROULETTE_BJ_DEMO=deal|stand|split` bets and plays a blackjack hand; with `ROULETTE_DEMO` set,
`ROULETTE_BJ_SHOE=8,6,8,10,…` stacks the next hand's ranks. `ROULETTE_HUD_SNAP=path` composites the
SwiftUI overlay over the `ROULETTE_SNAP` frame.
`ROULETTE_SLOT_DEMO=1` pulls the lever (`ROULETTE_SLOT_STOPS=a,b,c` fixes where the reels stop). `ROULETTE_CRAPS_DEMO=idle|roll|point|two` places bets and rolls
(`ROULETTE_CRAPS_ROLLS=4-4,5-1` fixes the dice). `ROULETTE_DICE_STATS=1` prints where 200 simulated throws come to rest.
`ROULETTE_CARD_DEMO=deal|play|idle` bets and deals at baccarat or three card poker (the camera picks
which).
`ROULETTE_SCREEN_DEMO=spin|pays|deal|draw|mark|play` drives the machines with a screen. `ROULETTE_TABLE_DEMO=idle|roll` bets at sic bo or Big Six and, with `roll`, turns the cage or
spins the wheel to a fixed result.
`ROULETTE_HOUSE_DEMO=bet|deal|play` bets and deals at Dealer's Hold'em, Five Card Stud, Three Bets,
Dragon Tiger, Casino War or Riverboat Stud (the camera picks which). `ROULETTE_LOBBY_TAB=tables|cards|poker|slots|video`
opens the lobby on that part of the directory, `ROULETTE_LOBBY_PICK=<id>` on that game. `ROULETTE_HOLDEM_DEMO=turn|showdown` sits down at hold'em with a fixed
deck.
`ROULETTE_CARD=rules|ledger|sound` opens a card; `ROULETTE_CALL=x,y` clicks the roulette felt at that layout point
(`1300,1860` is Voisins).

## Licence and contributions

Salle Verte is published under the [PolyForm Noncommercial License 1.0.0](LICENSE). It covers everything in the repository:
source, tools, rendered plates, symbols and textures. You may play it, study it, change it and share it, changed or not, for any
noncommercial purpose, and must pass on the licence and the [notice](NOTICE). Nobody may use it to make money: no selling it, no
paid or ad-supported versions, no real-money play, no use in a commercial product.

Fork it freely. This project does not take pull requests, issues or feature requests.

The name "Salle Verte" and its icon are not covered by the licence. A fork must use its own name and icon.
