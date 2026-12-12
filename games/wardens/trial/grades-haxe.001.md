| # | item | grade | seen |
|---|---|---|---|
| 1 | Window, resizable, framed, HUD at edges | met | Main.hx:237-239 Presentation EXPAND 1280x720, setResizable; :1799-1804 widens fov under 16:9; HUD placed from Presentation.getSafeVisible (:1753) |
| 2 | Title | met | title.png: "Wardens", "Best: 0:07", Play/Quit, warden standing in idle pose, intact, sword in hand; yaw turns at 0.6 rad/s (:1820) |
| 3 | Play fullscreen; Quit ends | met | :1598-1601 requestFullscreen(true); :1508 App.quit() |
| 4 | Pause | met | pause.png: Resume/Restart/Title and 0-100% slider; keys :1888; volume saved with best in save() (:1391-1395, :1644) |
| 5 | Game over | met | late.png: Time survived 0:09, Level 1, Enemies defeated 2, New best!, Restart/Title; code :1575-1594 |
| 6 | Ground, grid, walls | met | Shader grid on 40x40 plane (:331-341, ground.glsl); wall models around edge (:358-374); warden and enemies clamped to the arena (:1194, :804); wall seen at right in pause.png |
| 7 | Camera, sun, fill | met | :1787-1797 pitch 55, dist 14, exponential follow; directional sun with shadows plus fill light (:314-326) |
| 8 | Warden from four Adventurer parts | met | mergedFor on one skeleton (:443-448), Animations.glb applied (:487); intact and correctly posed in all shots |
| 9 | Moving | wrong | WASD/arrows/stick, normalised diagonal, faces motion, 5 m/s (:1141-1196), move.png fine; but dt is clamped to 0.05 (:1811), so below 20 fps she is slower than 5 m/s (shots run at 10-20 fps) |
| 10 | Touch stick | met | :1696-1700 stick created where a finger lands on play area (not on buttons) while PLAYING; :1719-1723 zeroed on lift; feeds readInput (:1161) |
| 11 | Touch buttons | met | pause button top right, switch bottom right once haveGun (:1672-1693, :1726-1737); button fingers aren't the stick |
| 12 | Animations | met | Idle/Run/Sword_Slash/Gun_Shoot/HitRecieve/Death used (:474-483, :1212-1242, :877-889); late.png shows death pose lying down; poses sound in shots |
| 13 | Attack from the waist up while moving | met | moving: playLayerAnimation(0, clip, "Abdomen") over the running base (:1044-1047) |
| 14 | 0.2 s blends | wrong | idle/run use 0.2 (:1241) but the standing attack fades 0.15 (:1048), death 0.2 on warden but enemies' hit/death 0.1 (:748,:754), hit layer 0.1 (:888), upper layer 0.1 (:1045) |
| 15 | Materials as authored | met | warden uses the glTF materials; enemy flash material copies base_color, metallic, roughness (:526-528, flash.glsl); surfaces differ in shots |
| 16 | Weapon in right hand | met | weapon mesh merged on the skeleton (:443-448); title.png sword in right hand, move.png and late.png sword at the hand |
| 17 | Sword | met | :1058-1092 every 0.8 s, reach 2 m, cos(60 deg) half-angle (120 deg arc), 10 damage (+5/blade) |
| 18 | Gun | met | :1094-1133 0.5 s, nearest within 12 m, 90 deg arc, shot 20 m/s glowing unlit sphere (:965-1020), first hit 6 damage |
| 19 | Both weapons | met | gun card sets holdGun (:1361); Q/either bumper/touch toggles (:1831-1833, :1877) |
| 20 | Health bar | met | green bar above her head tracking her via worldToScreen (:1464-1474); play.png, late.png (empty) |
| 21 | Enemies | met | other outfits' parts merged (:552-558), tinted red, Run; red varied humanoids in all play shots and crowd.png |
| 22 | Spawning and movement | met | edge points, out of view tried (:643-661), 2.5 m/s toward her (:799), pairwise push apart (:761-788); crowd.png spread out |
| 23 | Contact, health, death | met | 8/s per touching enemy (:844), hp 20+5/min (:617), Hit/Death clips, sink then release (:829-839) |
| 24 | Waves | met | cap = min(200, 5+10*floor(elapsed/30)) (:671-675); 5 at start |
| 25 | Gems | met | dropped on kill (:750), small green emissive spinning crystal (:906-915), pulled within 3 m (+feet) and +1 xp (:917-935); xp bar 2/5 in play-later.png |
| 26 | Death bursts | met | emitter max 2000, life 0.6, ADD, red to transparent, gravity, burstAt(40) (:428-437, :749) |
| 27 | Target ring | met | ring.glsl from world xz, radius = reach, pulse sin(time*2pi); thin ring in play.png |
| 28 | Spawn warnings | met | warn.glsl fills from the middle with fill passed as shape.w over 1 s (:697, :710) |
| 29 | Hit flash | met | flash.glsl lit skinned material, instance value 1 mixes to white for 0.1 s (:741-742, :810-813) |
| 30 | Experience bar, levels | met | bar and level number at top (play-later.png, :1760-1765); xpNeeded = 5*level gives 5, 10, 15 |
| 31 | Level up | met | pending levels open modal with 3 tiles of icon, name, text (:1541-1573); Ui focus for keys/pad; no shot of it |
| 32 | The cards | met | Sharper blade +5, Quick hands x0.85 on both weapons, Long reach +0.5, Gun once, More bullets only with gun (:1322-1330, :1352-1365) |
| 33 | Gear | met | random slot of an outfit not worn, "Witch Head" style names, bonuses per slot, new model built and swapped with syncAnimation (:1331-1380, :495-504) |
| 34 | Nine-slice skins | met | title.png/pause.png buttons and panel have unstretched corners (:1427-1451) |
| 35 | HUD | met | play shots: xp bar and level, time top left, Defeated and fps top right, gear and weapon icons bottom; all screen-space |
| 36 | Sound | met | five effects played (:1078, :1123, :866, :935, :1560); music looped, ducked to 0.5 in pause (:1638); Audio.setVolume |
| 37 | Run options | wrong | --enemies and --seed read (:250, :260), but the one Rng is also drawn by enemyReady's animation offset, which fires when an async mesh is ready (:600), and spawn points depend on camera blend, so the same seed doesn't reliably give the same enemies |
met 34, wrong 3, missing 0, can't tell 0
