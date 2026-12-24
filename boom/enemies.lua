local level = include("level.lua")
local sparks = include("sparks.lua")

-- How far the parts swing when an enemy walks.
local SWINGS = { leg_left = 0.7, leg_right = -0.7, torso = 0, arm_left = 0.2, arm_right = -0.2, head = 0.08 }

local RADIUS = 0.45
local SPEED_RANGE = 0.5
local SPEED_UP_SECONDS = 80
local FASTEST = 0.13
local TURN = 0.08
local BLOCKED = 0.1
local STEP = 5

local RISE_FRAMES = 70
local DEPTH = 1.8
local FALL_FRAMES = 25
local LIE_FRAMES = 90
local STUN_FRAMES = 12
local SLIDE = 0.85

local CLOSEST = 1.4
local REACH = 1.6
local ATTACK_FRAMES = 45
local HIT_FRAME = 20

local FIRST_COUNT = 3
local MOST_ENEMIES = 10
local SECONDS_PER_ENEMY = 15
local LONGEST_WAIT = 150
local SHORTEST_WAIT = 40
local SAFE_DISTANCE = 8

local SHADOW_SIZE = 32
local SHADOW_COLOR = 0
local TRANSPARENT = 32

local enemies = { list = {} }

local kind
local parts = {}
local wait = 0
local speed_up = 1

local function create_shadow()
  local pixels = buffer.create(SHADOW_SIZE * SHADOW_SIZE)
  local center = (SHADOW_SIZE - 1) / 2

  for row = 0, SHADOW_SIZE - 1 do
    for column = 0, SHADOW_SIZE - 1 do
      local is_inside = (row - center) ^ 2 + (column - center) ^ 2 < center ^ 2
      local is_dark = is_inside and (row + column) % 2 == 0

      buffer.writeu8(pixels, row * SHADOW_SIZE + column, is_dark and SHADOW_COLOR or TRANSPARENT)
    end
  end

  return { width = SHADOW_SIZE, height = SHADOW_SIZE, pixels = buffer.tostring(pixels) }
end

local shadow = create_shadow()

local function add_part(folder, name, x, y)
  local mesh = loadmesh(folder .. "/models/" .. kind.model .. "_" .. name .. ".obj")

  table.insert(parts, { mesh = mesh, x = x, y = y, swing = SWINGS[name], is_arm = y == kind.arm.y })
end

function enemies.load(folder, new_kind)
  kind = new_kind
  parts = {}
  add_part(folder, "leg_left", kind.leg.x, kind.leg.y)
  add_part(folder, "leg_right", -kind.leg.x, kind.leg.y)
  add_part(folder, "torso", 0, kind.leg.y)
  add_part(folder, "arm_left", kind.arm.x, kind.arm.y)
  add_part(folder, "arm_right", -kind.arm.x, kind.arm.y)
  add_part(folder, "head", 0, kind.head_y)
end

function enemies.clear()
  enemies.list = {}
  wait = 0
end

local function find_spawn(player)
  for _ = 1, 20 do
    local spawn = level.spawns[math.random(#level.spawns)]

    if (spawn.x - player.x) ^ 2 + (spawn.z - player.z) ^ 2 > SAFE_DISTANCE ^ 2 then
      return spawn
    end
  end

  return level.spawns[1]
end

local function add_enemy(player)
  local spawn = find_spawn(player)

  table.insert(enemies.list, {
    x = spawn.x,
    z = spawn.z,
    angle = math.random() * math.pi * 2,
    speed = kind.speed * (1 + math.random() * SPEED_RANGE),
    push_x = 0,
    push_z = 0,
    health = kind.health,
    state = "rising",
    frames = 0,
    walked = math.random() * 10,
  })
end

local function add_more(player, seconds)
  wait -= 1

  if wait <= 0 and #enemies.list < math.min(MOST_ENEMIES, FIRST_COUNT + seconds // SECONDS_PER_ENEMY) then
    add_enemy(player)
    wait = math.max(SHORTEST_WAIT, LONGEST_WAIT - seconds)
  end
end

local function set_state(enemy, state)
  enemy.state = state
  enemy.frames = 0
end

local function turn_to(enemy, angle)
  local difference = (angle - enemy.angle + math.pi) % (math.pi * 2) - math.pi
  enemy.angle += math.clamp(difference, -TURN, TURN)
end

local function keep_apart(enemy)
  for _, other in enemies.list do
    local away_x, away_z = enemy.x - other.x, enemy.z - other.z
    local distance = math.sqrt(away_x * away_x + away_z * away_z)

    if other ~= enemy and distance > 0 and distance < RADIUS * 2 then
      enemy.x += away_x / distance * 0.02
      enemy.z += away_z / distance * 0.02
    end
  end
end

local function find_speed(enemy)
  return math.min(FASTEST, enemy.speed * speed_up)
end

local function step_forward(enemy)
  local speed = find_speed(enemy)

  enemy.x -= math.sin(enemy.angle) * speed
  enemy.z -= math.cos(enemy.angle) * speed
  enemy.walked += speed
end

local function walk(enemy, player)
  local distance = math.sqrt((player.x - enemy.x) ^ 2 + (player.z - enemy.z) ^ 2)
  local goal_x, goal_z = player.x, player.z

  if not level.can_walk(enemy.x, enemy.z, player.x, player.z) then
    goal_x, goal_z = level.next_cell_center(enemy.x, enemy.z)
  end

  turn_to(enemy, math.atan2(enemy.x - goal_x, enemy.z - goal_z))

  if distance < REACH then
    if player.health > 0 then
      set_state(enemy, "attacking")
    end

    return
  end

  local speed = find_speed(enemy)
  local old_x, old_z = enemy.x, enemy.z

  step_forward(enemy)
  keep_apart(enemy)
  enemy.x, enemy.z = level.push_out(enemy.x, enemy.z, RADIUS)

  -- Something is in the way, so it steps to the side.
  if math.abs(enemy.x - old_x) + math.abs(enemy.z - old_z) < speed * BLOCKED then
    enemy.x += math.cos(enemy.angle) * speed
    enemy.z -= math.sin(enemy.angle) * speed
  end
end

local function keep_from_player(enemy, player)
  local away_x, away_z = enemy.x - player.x, enemy.z - player.z
  local distance = math.sqrt(away_x * away_x + away_z * away_z)

  if distance > 0 and distance < CLOSEST then
    enemy.x = player.x + away_x / distance * CLOSEST
    enemy.z = player.z + away_z / distance * CLOSEST
  end
end

local function attack(enemy, player, hurt_player)
  local distance = math.sqrt((player.x - enemy.x) ^ 2 + (player.z - enemy.z) ^ 2)

  if enemy.frames < HIT_FRAME then
    step_forward(enemy)
  elseif enemy.frames == HIT_FRAME and distance < REACH * 1.3 then
    hurt_player(kind.damage)
  end

  if enemy.frames >= ATTACK_FRAMES then
    set_state(enemy, "walking")
  end
end

local function slide(enemy)
  enemy.x, enemy.z = level.push_out(enemy.x + enemy.push_x, enemy.z + enemy.push_z, RADIUS)
  enemy.push_x *= SLIDE
  enemy.push_z *= SLIDE
end

local function update_enemy(enemy, player, hurt_player)
  enemy.frames += 1
  slide(enemy)

  if enemy.state == "rising" then
    if enemy.frames % 6 == 0 then
      sparks.add(enemy.x, 0.1, enemy.z, kind.dirt_color, 3)
    end

    if enemy.frames >= RISE_FRAMES then
      set_state(enemy, "walking")
    end
  elseif enemy.state == "walking" then
    walk(enemy, player)
  elseif enemy.state == "attacking" then
    attack(enemy, player, hurt_player)
  elseif enemy.state == "stunned" and enemy.frames >= STUN_FRAMES then
    set_state(enemy, "walking")
  end
end

function enemies.update(player, seconds, hurt_player)
  speed_up = 1 + seconds / SPEED_UP_SECONDS
  level.find_ways(player.x, player.z)
  add_more(player, seconds)

  for i = #enemies.list, 1, -1 do
    local enemy = enemies.list[i]
    update_enemy(enemy, player, hurt_player)
    keep_from_player(enemy, player)

    if enemy.state == "dying" and enemy.frames > FALL_FRAMES + LIE_FRAMES then
      table.remove(enemies.list, i)
    end
  end
end

-- Returns the enemies in front of a position, the closest first.
function enemies.find_targets(x, z, forward_x, forward_z, range, spread)
  local targets = {}

  for _, enemy in enemies.list do
    local to_x, to_z = enemy.x - x, enemy.z - z
    local ahead = to_x * forward_x + to_z * forward_z
    local beside = math.abs(to_x * forward_z - to_z * forward_x)

    local is_in_front = ahead > 0 and ahead < range and beside < RADIUS + ahead * spread

    if enemy.state ~= "dying" and is_in_front and level.can_see(x, z, enemy.x, enemy.z) then
      enemy.ahead = ahead
      table.insert(targets, enemy)
    end
  end

  table.sort(targets, function(first, second)
    return first.ahead < second.ahead
  end)

  return targets
end

-- Returns true if this killed it.
function enemies.hit(enemy, damage, push_x, push_z)
  enemy.health -= damage
  enemy.push_x, enemy.push_z = push_x, push_z
  sparks.add(enemy.x, 1.2, enemy.z, kind.blood_color, 8)

  local is_dead = enemy.health <= 0

  if is_dead then
    set_state(enemy, "dying")
  elseif enemy.state ~= "rising" then
    set_state(enemy, "stunned")
  end

  return is_dead
end

local function draw_enemy(enemy)
  local y, pitch, arms = 0, 0, 0
  local step = math.sin(enemy.walked * STEP)

  if enemy.state == "rising" then
    y = -DEPTH * (1 - enemy.frames / RISE_FRAMES)
    arms = 1
  elseif enemy.state == "attacking" then
    local swing = math.sin(math.min(enemy.frames / ATTACK_FRAMES, 1) * math.pi)
    pitch, arms = -swing * 0.2, swing * 0.9
  elseif enemy.state == "stunned" then
    pitch = 0.25 * (1 - enemy.frames / STUN_FRAMES)
  elseif enemy.state == "dying" then
    pitch = math.min(enemy.frames / FALL_FRAMES, 1) ^ 2 * math.pi / 2
    y = 0.2 * pitch - math.max(0, enemy.frames - FALL_FRAMES - LIE_FRAMES / 2) * 0.015
  end

  local sin_angle, cos_angle = math.sin(enemy.angle), math.cos(enemy.angle)
  local sin_pitch, cos_pitch = math.sin(pitch), math.cos(pitch)

  for _, part in parts do
    local x = enemy.x + cos_angle * part.x + sin_angle * sin_pitch * part.y
    local z = enemy.z - sin_angle * part.x + cos_angle * sin_pitch * part.y

    drawmesh(
      part.mesh, x, y + cos_pitch * part.y, z,
      pitch + step * part.swing + (part.is_arm and arms or 0), enemy.angle
    )
  end
end

function enemies.draw(player_x, player_z)
  for _, enemy in enemies.list do
    if (enemy.x - player_x) ^ 2 + (enemy.z - player_z) ^ 2 < level.sight ^ 2 then
      projectspr(shadow, 0, enemy.x, 0.02, enemy.z, math.pi / 2, 0, 0, 1.3)
      draw_enemy(enemy)
    end
  end
end

return enemies
