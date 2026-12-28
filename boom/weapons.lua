local controls = include("controls.lua")
local level = include("level.lua")
local enemies = include("enemies.lua")

local FLASH_FRAMES = 3
local FLASH_COLOR = 13
local FLASH_LIGHT = 15
local STEP = 1.3

local BULLETS = 12
local GUNS = {
  pistol = { damage = 1, frames = 16, spread = 0.02, push = 0.02, ammo = 15 },
  shotgun = { damage = 5, frames = 45, spread = 0.25, range = 7, push = 0.12, ammo = 8, hits_all = true },
  machinegun = { damage = 1, frames = 6, spread = 0.03, push = 0.01, ammo = 40 },
}
local LOOKS = {
  pistol = { y = -0.38, size = 1.2, note = 6 },
  shotgun = { y = -0.45, size = 1.1, note = -4 },
  machinegun = { y = -0.4, size = 1.25, note = 10 },
}
local SHOVEL = { damage = 2, spread = 0.7, range = 2.6, push = 0.6, hits_all = true }
local SWING_FRAMES = 14
local SHOVEL_FRAMES = 100

local HIT_VOLUME = 0.3
local VOLUME_PER_HIT = 0.2

local weapons = {}

local meshes = {}
local shovel
local gun, main_gun, ammo
local wait, longest_wait, flash_frames, swing_frames, shovel_wait

local shot_sound = loadsound("noise")
shot_sound.decay = 0.16
shot_sound.sustain = 0

local swing_sound = loadsound("noise")
swing_sound.decay = 0.07
swing_sound.sustain = 0

local hit_sound = loadsound("noise")
hit_sound.decay = 0.3
hit_sound.sustain = 0

function weapons.load(folder)
  for name in GUNS do
    meshes[name] = loadmesh(folder .. "/models/" .. name .. ".obj")
  end

  shovel = loadmesh(folder .. "/models/shovel.obj")
end

function weapons.reset()
  gun, main_gun = "pistol", nil
  ammo = { pistol = GUNS.pistol.ammo }
  wait, longest_wait, flash_frames, swing_frames, shovel_wait = 0, 1, 0, 0, 0
end

function weapons.ammo()
  return ammo[gun]
end

function weapons.add_bullets()
  ammo.pistol += BULLETS
end

-- There is room for one main gun, so a new one replaces it.
function weapons.take(name)
  local bullets_left = main_gun == name and ammo[name] or 0

  gun, main_gun = name, name
  ammo[name] = bullets_left + GUNS[name].ammo
end

-- Returns the enemies that died.
local function attack(weapon, player)
  local forward_x, forward_z = math.sin(player.angle), math.cos(player.angle)
  local range = math.min(weapon.range or level.sight, level.find_cover(player.x, player.z, forward_x, forward_z))
  local targets = enemies.find_targets(player.x, player.z, forward_x, forward_z, range, weapon.spread)
  local hits = weapon.hits_all and #targets or math.min(1, #targets)
  local killed = {}

  for i = 1, hits do
    if enemies.hit(targets[i], weapon.damage, forward_x * weapon.push, forward_z * weapon.push) then
      table.insert(killed, targets[i])
    end
  end

  if hits > 0 then
    playsound(hit_sound, 2, -14, math.min(1, HIT_VOLUME + hits * VOLUME_PER_HIT))
  end

  return killed
end

local function shoot(player)
  local shot_gun = GUNS[gun]

  if ammo[gun] == 0 then
    return {}
  end

  ammo[gun] -= 1
  flash_frames = FLASH_FRAMES
  wait, longest_wait = shot_gun.frames, shot_gun.frames
  playsound(shot_sound, 0, LOOKS[gun].note, 0.6)

  if gun == main_gun and ammo[gun] == 0 then
    gun, main_gun = "pistol", nil
  end

  return attack(shot_gun, player)
end

local function swing(player)
  swing_frames, shovel_wait = SWING_FRAMES, SHOVEL_FRAMES
  playsound(swing_sound, 0, 18, 0.3)

  return attack(SHOVEL, player)
end

function weapons.update(player)
  wait = math.max(0, wait - 1)
  flash_frames = math.max(0, flash_frames - 1)
  swing_frames = math.max(0, swing_frames - 1)
  shovel_wait = math.max(0, shovel_wait - 1)

  if controls.is_swapping() and main_gun then
    gun = gun == "pistol" and main_gun or "pistol"
  end

  if controls.is_hitting() and shovel_wait == 0 then
    return swing(player)
  elseif controls.is_shooting() and wait == 0 and swing_frames == 0 then
    return shoot(player)
  end

  return {}
end

-- From 0 to 1. The shovel is ready at 1.
function weapons.shovel_progress()
  return 1 - shovel_wait / SHOVEL_FRAMES
end

local function draw_shovel()
  local progress = 1 - swing_frames / SWING_FRAMES

  drawmesh(shovel, 0.3 - progress * 0.45, -0.38, 0.6, 0.5, 0, 1 - progress * 2.2)
end

function weapons.draw(player)
  local sway = math.sin(player.walked * STEP) * 0.012
  local bounce = math.abs(math.cos(player.walked * STEP)) * 0.012
  local recoil = wait / longest_wait
  local look = LOOKS[gun]

  camera3d()

  if swing_frames > 0 then
    draw_shovel()
    return
  end

  drawmesh(meshes[gun], 0.24 + sway, look.y - bounce, 0.75 - recoil * 0.08, -recoil * 0.15, -0.2, 0, look.size)

  local x, y = project3d(0.18 + sway, -0.27 - bounce, 1.2)

  if x and y and flash_frames > 0 then
    fillcircle(x, y, 10 + flash_frames * 3, FLASH_COLOR)
    fillcircle(x, y, 5 + flash_frames * 2, FLASH_LIGHT)
  end
end

return weapons
