chdir(appdir())

local SCREEN_WIDTH, SCREEN_HEIGHT = 320, 240
local HILLS_TOP = 136
local GROUND_TOP = 184
local RECORD_FILE = "/home/dash.txt"

local PLAYER_X = 40
local GRAVITY = 0.4
local STOMP_SPEED = 12
local JUMP_SPEED = 7
local SHORT_JUMP_SPEED = 3
local HEIGHT = 20

local START_SPEED = 3.5
local FASTEST_SPEED = 8
local SPEED_GAIN = 0.0015
local PIXELS_PER_POINT = 12
local POINTS_PER_BEEP = 100
local FIRST_BAT_SCORE = 200
local BAT_CHANCE = 0.3
local BAT_HEIGHTS = { 2, 16, 40 }
local MOST_CACTUSES = 3
local CACTUS_WIDTH = 14
-- The gap is in frames, so there is always enough time to land and jump again.
local SHORTEST_GAP, LONGEST_GAP = 50, 100
local FRAMES_BEFORE_RESTART = 30

local SKY_COLOR = 11
local HILL_COLOR = 9
local TEXT_COLOR = 4
local BOX_COLOR = 3

local BAT, CACTUS = 2, 5
local BAT_FRAMES = 3

local sprites = loadspr("sprites.png", 24, 24)
local ground = loadspr("ground.png")
local hills = loadspr("hills.png")
local cloud = loadspr("cloud.png")

local CLOUDS = { { x = 30, y = 30 }, { x = 170, y = 60 }, { x = 290, y = 24 } }

local function make_sound(name, decay)
  local sound = loadsound(name)

  sound.decay = decay
  sound.sustain = 0

  return sound
end

local jump_sound = make_sound("square", 0.1)
local point_sound = make_sound("triangle", 0.4)
local stomp_sound = make_sound("noise", 0.08)
local crash_sound = make_sound("noise", 0.5)

local best = 0
local frames, distance, speed, height, fall_speed, obstacles, next_gap, dead_frames

local function restart()
  frames, distance, speed = 0, 0, START_SPEED
  height, fall_speed = 0, 0
  obstacles, next_gap = {}, SHORTEST_GAP
  dead_frames = nil
end

local function get_score()
  return distance // PIXELS_PER_POINT
end

local function is_jump_held()
  local _, _, buttons = mouse()

  return key("space") or btn(2) or btn(4) or buttons == 1
end

local function add_obstacle()
  if get_score() > FIRST_BAT_SCORE and math.random() < BAT_CHANCE then
    local bat_height = BAT_HEIGHTS[math.random(#BAT_HEIGHTS)]
    table.insert(obstacles, { x = SCREEN_WIDTH, bottom = bat_height, width = 20, height = 14, is_bat = true })
  else
    local count = math.random(MOST_CACTUSES)
    table.insert(obstacles, { x = SCREEN_WIDTH, bottom = 0, width = count * CACTUS_WIDTH, height = 16, count = count })
  end

  next_gap = math.random(SHORTEST_GAP, LONGEST_GAP)
end

local function move_obstacles()
  local last = obstacles[#obstacles]

  if last == nil or last.x + last.width < SCREEN_WIDTH - next_gap * speed then
    add_obstacle()
  end

  for _, obstacle in obstacles do
    obstacle.x -= speed
  end

  if obstacles[1].x < -obstacles[1].width then
    table.remove(obstacles, 1)
  end
end

local function move_player()
  if height > 0 and btnp(3) then
    fall_speed = STOMP_SPEED
  elseif height == 0 and is_jump_held() then
    fall_speed = -JUMP_SPEED
    playsound(jump_sound, nil, 12, 0.5)
  elseif height > 0 and not is_jump_held() then
    fall_speed = math.max(fall_speed, -SHORT_JUMP_SPEED)
  end

  height = math.max(0, height - fall_speed)

  if height > 0 then
    fall_speed += GRAVITY
    return
  end

  if fall_speed >= STOMP_SPEED then
    playsound(stomp_sound, nil, -12)
  end

  fall_speed = 0
end

-- The player's box is a bit smaller than the sprite.
local function is_hit()
  local left, right = PLAYER_X + 6, PLAYER_X + 18

  for _, obstacle in obstacles do
    local is_beside = right <= obstacle.x + 2 or left >= obstacle.x + obstacle.width - 2
    local is_above = height >= obstacle.bottom + obstacle.height - 2
    local is_below = height + HEIGHT <= obstacle.bottom

    if not (is_beside or is_above or is_below) then
      return true
    end
  end

  return false
end

local function die()
  dead_frames = 0
  playsound(crash_sound, nil, -12)

  if get_score() > best then
    best = get_score()
    store(RECORD_FILE, tostring(best))
  end
end

function _init()
  best = tonumber(fetch(RECORD_FILE) or "") or 0
  restart()
end

function _update()
  if keyp("escape") then exit() end

  if dead_frames then
    dead_frames += 1

    if dead_frames > FRAMES_BEFORE_RESTART and (is_jump_held() or keyp("enter")) then
      restart()
    end

    return
  end

  local old_score = get_score()

  frames += 1
  speed = math.min(speed + SPEED_GAIN, FASTEST_SPEED)
  distance += speed
  move_obstacles()
  move_player()

  if get_score() // POINTS_PER_BEEP > old_score // POINTS_PER_BEEP then
    playsound(point_sound, nil, 19, 0.5)
  end

  if is_hit() then
    die()
  end
end

-- Draws a row of the same sprite. Slower rows look farther away.
local function draw_row(sprite, y, row_speed)
  for x = -(distance * row_speed % sprite.width), SCREEN_WIDTH, sprite.width do
    drawspr(sprite, 0, x, y)
  end
end

local function draw_background()
  clear(SKY_COLOR)

  for _, place in CLOUDS do
    local range = SCREEN_WIDTH + cloud.width
    drawspr(cloud, 0, (place.x - distance * 0.1) % range - cloud.width, place.y)
  end

  draw_row(hills, HILLS_TOP, 0.3)
  fillrect(0, HILLS_TOP + hills.height, SCREEN_WIDTH, SCREEN_HEIGHT, HILL_COLOR)
  draw_row(ground, GROUND_TOP, 1)
end

local function draw_obstacle(obstacle)
  local y = GROUND_TOP - obstacle.bottom - sprites.height

  if obstacle.is_bat then
    drawspr(sprites, BAT + frames // 8 % BAT_FRAMES, obstacle.x - 2, y + 4)
    return
  end

  for i = 0, obstacle.count - 1 do
    drawspr(sprites, CACTUS, obstacle.x + i * CACTUS_WIDTH - 5, y + 1)
  end
end

local function draw_player()
  local step = height == 0 and frames // 5 % 2 or 1

  drawspr(sprites, step, PLAYER_X, GROUND_TOP + 1 - height - sprites.height)
end

local function draw_centered(label, y, scale, color)
  text(label, (SCREEN_WIDTH - #label * 8 * scale) / 2, y, color, scale)
end

function _draw()
  draw_background()

  for _, obstacle in obstacles do
    draw_obstacle(obstacle)
  end

  draw_player()
  text(string.format("Best %05d  %05d", best, get_score()), 180, 6, TEXT_COLOR)

  if dead_frames then
    fillrect(80, 84, 160, 52, BOX_COLOR)
    draw_centered("GAME OVER", 92, 2, TEXT_COLOR)
    draw_centered("Space: play again", 120, 1, TEXT_COLOR)
  elseif distance < SCREEN_WIDTH * 2 then
    draw_centered("Space: jump   Down: stomp", 212, 1, SKY_COLOR)
  end
end
