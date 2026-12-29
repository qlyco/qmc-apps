-- Useful things that killed enemies leave behind for a while.
local weapons = include("weapons.lua")

local LIFE_FRAMES = 1200
local BLINK_FRAMES = 300

local REACH = 1.2
local HEIGHT = 0.7
local TURN = 0.04
local BEAM_TOP = 4
local BEAM_WIDTH = 0.08

local HEALTH = 25
local FULL_HEALTH = 100

-- How many of each kind twenty enemies leave behind. The others leave nothing.
local ROUND_SIZE = 20
local ROUND = { bullets = 6, heart = 2, shotgun = 1, machinegun = 1 }
local KINDS = {
  bullets = { label = "Bullets", color = 14, size = 1 },
  heart = { label = "Health", color = 6, size = 1 },
  shotgun = { label = "Shotgun", color = 23, size = 2.2 },
  machinegun = { label = "Machine gun", color = 23, size = 2.2 },
}

local drops = {}

local meshes = {}
local list = {}
local round = {}

local pick_sound = loadsound("square")
pick_sound.decay = 0.15
pick_sound.sustain = 0

function drops.load(folder)
  for kind in KINDS do
    meshes[kind] = loadmesh(folder .. "/models/" .. kind .. ".obj")
  end
end

function drops.clear()
  list, round = {}, {}
end

local function fill_round()
  for kind, count in ROUND do
    for _ = 1, count do
      table.insert(round, kind)
    end
  end

  while #round < ROUND_SIZE do
    table.insert(round, "nothing")
  end
end

function drops.add(x, z)
  if #round == 0 then
    fill_round()
  end

  local kind = table.remove(round, math.random(#round))

  if kind ~= "nothing" then
    table.insert(list, { kind = kind, x = x, z = z, frames = LIFE_FRAMES })
  end
end

local function take(kind, player)
  if kind == "bullets" then
    weapons.add_bullets()
  elseif kind == "heart" then
    player.health = math.min(FULL_HEALTH, player.health + HEALTH)
  else
    weapons.take(kind)
  end

  playsound(pick_sound, 3, 12, 0.4)
end

-- Returns the name of a drop when the player takes it.
function drops.update(player)
  local label = nil

  for i = #list, 1, -1 do
    local drop = list[i]
    drop.frames -= 1

    if (drop.x - player.x) ^ 2 + (drop.z - player.z) ^ 2 < REACH ^ 2 then
      take(drop.kind, player)
      label = KINDS[drop.kind].label
      table.remove(list, i)
    elseif drop.frames <= 0 then
      table.remove(list, i)
    end
  end

  return label
end

local function is_visible(drop)
  return drop.frames > BLINK_FRAMES or drop.frames % 20 < 12
end

function drops.draw()
  for _, drop in list do
    if is_visible(drop) then
      drawmesh(meshes[drop.kind], drop.x, HEIGHT, drop.z, 0, drop.frames * TURN, 0, KINDS[drop.kind].size)
    end
  end
end

local function draw_thick_line(x1, y1, x2, y2, width, color)
  local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
  local side_x, side_y = (y2 - y1) / length * width / 2, (x1 - x2) / length * width / 2

  filltriangle(x1 - side_x, y1 - side_y, x1 + side_x, y1 + side_y, x2 + side_x, y2 + side_y, color)
  filltriangle(x1 - side_x, y1 - side_y, x2 + side_x, y2 + side_y, x2 - side_x, y2 - side_y, color)
end

-- A line of light shows where a drop is, also in the fog.
function drops.draw_beams()
  for _, drop in list do
    local top_x, top_y, size, distance = project3d(drop.x, BEAM_TOP, drop.z)
    local bottom_x, bottom_y = project3d(drop.x, HEIGHT + 0.5, drop.z)

    if top_x and bottom_x and is_visible(drop) then
      depth(distance)
      draw_thick_line(top_x, top_y, bottom_x, bottom_y, math.max(1, size * BEAM_WIDTH), KINDS[drop.kind].color)
    end
  end

  depth()
end

return drops
