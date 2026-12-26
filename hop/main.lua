chdir(appdir())

local ui = include("libui")
local models = include("models.lua")
local lanes = include("lanes.lua")

local SCREEN_WIDTH = 640
local PLAYER_Y = 236
local FOLDER = "models"
local RECORD_FILE = "/home/hop.txt"

local FIRST_ROW = -8
local ROWS_BEHIND = 7
local ROWS_AHEAD = 11
local EDGE = 14
local OUT_OF_MAP = 6.5
local WATER_LEVEL = -0.25

local HOP_FRAMES = 9
local HOP_HEIGHT = 0.55
local TURN = 0.3
local PLAYER_REACH = 0.22
local LOG_REACH = 0.1
local DEAD_FRAMES = 50
local FLAT = 0.12

local CRAWL = 0.008
local FASTEST_CRAWL = 0.02
local CRAWL_GROWS = 0.0001
local CATCH_UP = 0.06
local CATCH_UP_ROWS = 1
local TOO_SLOW_ROWS = 4.6

local ANIMALS = {
  { name = "chick", size = 0.5 },
  { name = "bunny", size = 0.52 },
  { name = "cat", size = 0.55 },
  { name = "dog", size = 0.55 },
  { name = "fox", size = 0.55 },
  { name = "pig", size = 0.55 },
  { name = "cow", size = 0.55 },
  { name = "panda", size = 0.55 },
  { name = "penguin", size = 0.5 },
  { name = "elephant", size = 0.5 },
}

local GRASS_COLOR = 18
local OTHER_GRASS_COLOR = 29
local OUTSIDE_COLOR = 16
local OTHER_OUTSIDE_COLOR = 28
local ROAD_COLOR = 1
local LINE_COLOR = 2
local WATER_COLOR = 26
local BANK_COLOR = 9
local RAIL_COLOR = 13
local WARNING_COLOR = 6
local FOAM_COLOR = 3
local SHADOW_COLORS = { grass = 17, road = 0, rail = 0 }
local DARK = 0
local WHITE = 3
local PLAY_COLOR = 17

local function make_sound(name, decay)
  local sound = loadsound(name)

  sound.decay = decay
  sound.sustain = 0

  return sound
end

local hop_sound = make_sound("triangle", 0.1)
local bump_sound = make_sound("square", 0.05)
local crash_sound = make_sound("noise", 0.5)
local splash_sound = make_sound("noise", 0.7)
local bell_sound = make_sound("square", 0.15)
local record_sound = make_sound("triangle", 1)
local RECORD_NOTES = { 0, 4, 7, 12 }

local rows = {}
local last_row = FIRST_ROW - 1
local camera_x, camera_z = 0, 0
local player = {}
local score = 0
local best = 0
local animal_number = 1
local animal_models = {}
local is_in_menu = true
local is_record = false
local frames = 0

local function get_animal(number)
  local animal = ANIMALS[number]

  if animal_models[number] == nil then
    animal_models[number] = models.load(FOLDER .. "/" .. animal.name .. ".obj", animal.size)
  end

  return animal_models[number]
end

local function load_record()
  if fstat(RECORD_FILE) == "file" then
    local lines = fetch(RECORD_FILE):split("\n")

    best = tonumber(lines[1]) or 0
    animal_number = math.clamp(tonumber(lines[2]) or 1, 1, #ANIMALS)
  end
end

local function store_record()
  store(RECORD_FILE, best .. "\n" .. animal_number)
end

local function add_rows()
  while last_row < camera_z + ROWS_AHEAD do
    last_row += 1
    rows[last_row] = lanes.make(last_row)
  end

  for number in rows do
    if number < camera_z - ROWS_BEHIND - 1 then
      rows[number] = nil
    end
  end
end

local function restart()
  rows = {}
  last_row = FIRST_ROW - 1
  camera_x, camera_z = 0, 0
  score = 0
  is_record = false
  player = {
    x = 0, z = 0, up = 0, angle = math.pi, goal_angle = math.pi, squash = 1,
    hop_frame = 0, from_x = 0, from_z = 0, to_x = 0, to_z = 0, death = nil, dead_frames = 0,
  }
  lanes.restart(FIRST_ROW)
  add_rows()
end

local function die(death)
  player.death = death
  player.up = 0
  player.dead_frames = 0
  playsound(death == "water" and splash_sound or crash_sound, 1, death == "water" and 12 or -12)

  if score > best then
    best = score
    is_record = true
    store_record()

    for i, note in RECORD_NOTES do
      playsound(record_sound, i - 1, note, 0.4)
    end
  end
end

local function hop(step_x, step_z, angle)
  if player.hop_frame > 0 then
    player.next_hop = { step_x, step_z, angle }
    return
  end

  local to_x, to_z = player.x + step_x, player.z + step_z
  local lane = rows[to_z]
  local is_on_ground = lane == nil or lane.kind ~= "water"

  if is_on_ground then
    to_x = math.round(to_x)
  end

  player.goal_angle = angle

  if lane == nil or lane.blocked[to_x] or (is_on_ground and math.abs(to_x) > lanes.LAST_COLUMN) then
    playsound(bump_sound, 2, -12, 0.4)
    return
  end

  player.from_x, player.from_z = player.x, player.z
  player.to_x, player.to_z = to_x, to_z
  player.hop_frame = 1
  playsound(hop_sound, 2, math.random(10, 14), 0.7)
end

local function land()
  player.hop_frame = 0
  player.x, player.z, player.up = player.to_x, player.to_z, 0
  player.squash = 0.7
  score = math.max(score, player.z)

  if player.next_hop then
    local next_hop = player.next_hop

    player.next_hop = nil
    hop(next_hop[1], next_hop[2], next_hop[3])
  end
end

local function move_hop()
  local part = player.hop_frame / HOP_FRAMES

  player.x = player.from_x + (player.to_x - player.from_x) * part
  player.z = player.from_z + (player.to_z - player.from_z) * part
  player.up = math.sin(part * math.pi) * HOP_HEIGHT
  player.squash = 1.15
  player.hop_frame += 1

  if player.hop_frame > HOP_FRAMES then
    land()
  end
end

local function check_danger()
  local lane = rows[math.round(player.z)]

  if lane == nil then
    return
  end

  if (lane.kind == "road" or lane.kind == "rail") and lanes.find(lane, player.x, PLAYER_REACH) then
    die("hit")
  elseif lane.kind == "water" and player.hop_frame == 0 then
    local log = lanes.find(lane, player.x, LOG_REACH)

    if log == nil or math.abs(player.x) > OUT_OF_MAP then
      die("water")
    else
      player.x += lane.speed * lane.direction
    end
  end

  if not player.death and player.z < camera_z - TOO_SLOW_ROWS then
    die("slow")
  end
end

local function turn_player()
  local difference = (player.goal_angle - player.angle + math.pi) % (math.pi * 2) - math.pi

  player.angle += difference * TURN
  player.squash += (1 - player.squash) * 0.25
end

local function use_keys()
  if btnp(2) or keyp("space") then
    hop(0, 1, math.pi)
  elseif btnp(3) then
    hop(0, -1, 0)
  elseif btnp(0) then
    hop(-1, 0, -math.pi / 2)
  elseif btnp(1) then
    hop(1, 0, math.pi / 2)
  end
end

local function move_camera()
  local crawl = score > 0 and math.min(CRAWL + score * CRAWL_GROWS, FASTEST_CRAWL) or 0

  camera_z += math.max(crawl, (player.z - CATCH_UP_ROWS - camera_z) * CATCH_UP)
  camera_x += (player.x * 0.5 - camera_x) * CATCH_UP
end

local function ring_bell()
  for _, lane in rows do
    if lane.kind == "rail" and lane.wait > 0 and lane.wait < lanes.WARNING_FRAMES and lane.wait % 20 == 0 then
      playsound(bell_sound, 3, lane.wait % 40 == 0 and 14 or 10, 0.35)
    end
  end
end

local function update_game()
  if keyp("escape") then
    is_in_menu = true
    return
  end

  if player.death then
    player.dead_frames += 1

    if player.dead_frames > DEAD_FRAMES and (keyp("enter") or keyp("space")) then
      restart()
    end

    return
  end

  use_keys()

  if player.hop_frame > 0 then
    move_hop()
  end

  turn_player()
  check_danger()
  move_camera()
  add_rows()
  ring_bell()
end

local function start_game()
  is_in_menu = false
  store_record()
  restart()
end

local function change_animal(step)
  animal_number = (animal_number - 1 + step) % #ANIMALS + 1
end

local function update_menu()
  if keyp("escape") then exit() end
  if btnp(0) then change_animal(-1) end
  if btnp(1) then change_animal(1) end
  if keyp("enter") or keyp("space") then start_game() end
end

function _init()
  clear(DARK)
  lanes.load(FOLDER)
  load_record()

  palette(OTHER_GRASS_COLOR, 88, 187, 69)
  palette(OUTSIDE_COLOR, 70, 160, 62)
  palette(OTHER_OUTSIDE_COLOR, 64, 150, 58)
  palette(RAIL_COLOR, 134, 122, 110)
  restart()
end

function _update()
  frames += 1

  for _, lane in rows do
    lanes.update(lane)
  end

  if is_in_menu then update_menu() else update_game() end
end

local function to_screen(x, up, z)
  local screen_x, screen_y = models.project(x - camera_x, up, z - camera_z)
  return SCREEN_WIDTH / 2 + screen_x, PLAYER_Y + screen_y
end

local function fill_four(ax, ay, bx, by, cx, cy, dx, dy, fill_color)
  filltriangle(ax, ay, bx, by, cx, cy, fill_color)
  filltriangle(ax, ay, cx, cy, dx, dy, fill_color)
end

local function fill_floor(left, right, front, back, up, fill_color)
  local ax, ay = to_screen(left, up, front)
  local bx, by = to_screen(left, up, back)
  local cx, cy = to_screen(right, up, back)
  local dx, dy = to_screen(right, up, front)

  fill_four(ax, ay, bx, by, cx, cy, dx, dy, fill_color)
end

local function fill_bank(z)
  local ax, ay = to_screen(-EDGE, WATER_LEVEL, z)
  local bx, by = to_screen(-EDGE, 0, z)
  local cx, cy = to_screen(EDGE, 0, z)
  local dx, dy = to_screen(EDGE, WATER_LEVEL, z)

  fill_four(ax, ay, bx, by, cx, cy, dx, dy, BANK_COLOR)
end

local function draw_grass(lane, front, back)
  local is_other = lane.row % 2 == 0
  local edge = lanes.LAST_COLUMN + 0.5

  fill_floor(-EDGE, EDGE, front, back, 0, is_other and OTHER_OUTSIDE_COLOR or OUTSIDE_COLOR)
  fill_floor(-edge, edge, front, back, 0, is_other and OTHER_GRASS_COLOR or GRASS_COLOR)
end

local function draw_road(lane, front, back)
  local next_lane = rows[lane.row + 1]

  fill_floor(-EDGE, EDGE, front, back, 0, ROAD_COLOR)

  if next_lane and next_lane.kind == "road" then
    for x = -EDGE, EDGE, 1.5 do
      fill_floor(x, x + 0.7, back - 0.04, back + 0.02, 0, LINE_COLOR)
    end
  end
end

local function draw_floor(lane)
  local front, back = lane.row - 0.5, lane.row + 0.5

  if lane.kind == "grass" then
    draw_grass(lane, front, back)
  elseif lane.kind == "road" then
    draw_road(lane, front, back)
  elseif lane.kind == "rail" then
    local is_warning = lane.wait > 0 and lane.wait < lanes.WARNING_FRAMES and lane.wait % 20 < 10
    fill_floor(-EDGE, EDGE, front, back, 0, is_warning and WARNING_COLOR or RAIL_COLOR)
  else
    local next_lane = rows[lane.row + 1]

    fill_floor(-EDGE, EDGE, front, back, WATER_LEVEL, WATER_COLOR)

    if next_lane and next_lane.kind ~= "water" then
      fill_bank(back)
    end
  end
end

local function draw_splash(x, y)
  for ring = 0, 2 do
    local radius = player.dead_frames * 0.6 - ring * 6

    if radius > 0 and radius < 26 then
      circle(x, y, radius, FOAM_COLOR)
    end
  end
end

local function draw_player()
  local lane = rows[math.round(player.z)]
  local ground = lane and lane.kind == "water" and WATER_LEVEL + 0.2 or 0
  local x, y = to_screen(player.x, ground + player.up, player.z)

  if player.death == "water" then
    draw_splash(to_screen(player.x, WATER_LEVEL, player.z))
    return
  end

  local squash = player.death == "hit" and FLAT or player.squash
  local shadow_color = player.up == 0 and lane and SHADOW_COLORS[lane.kind] or nil

  models.draw(get_animal(animal_number), x, y, player.angle, 1, squash, shadow_color)
end

-- Tracks and logs are under the animal, and a flat animal is under the cars.
local function find_layer(thing, lane)
  if thing == player then
    return player.death == "hit" and 2 or 3
  end

  return (thing.is_floor or lane.kind == "water") and 1 or 3
end

local function draw_things(lane, has_player)
  local things = table.clone(lane.things)
  local level = lane.kind == "water" and WATER_LEVEL or 0

  if has_player then
    table.insert(things, player)
  end

  table.sort(things, function(first, second)
    local first_layer, second_layer = find_layer(first, lane), find_layer(second, lane)

    if first_layer ~= second_layer then
      return first_layer < second_layer
    end

    return first.x < second.x
  end)

  for _, thing in things do
    if thing == player then
      draw_player()
    else
      local x, y = to_screen(thing.x, level, lane.row)
      models.draw_picture(thing.picture, x // 1, y // 1)
    end
  end
end

local function draw_world()
  local first, last = math.floor(camera_z) - ROWS_BEHIND, math.floor(camera_z) + ROWS_AHEAD
  local player_row = math.ceil(player.z - 0.5)

  clear(WATER_COLOR)

  for row = last, first, -1 do
    if rows[row] then draw_floor(rows[row]) end
  end

  for row = last, first, -1 do
    if rows[row] then
      draw_things(rows[row], row == player_row and not is_in_menu)
    end
  end
end

local function draw_outlined(label, x, y, scale)
  for step_x = -1, 1 do
    for step_y = -1, 1 do
      text(label, x + step_x * scale, y + step_y * scale, DARK, scale)
    end
  end

  text(label, x, y, WHITE, scale)
end

local function draw_menu()
  local animal = ANIMALS[animal_number]

  fillrect(200, 24, 240, 312, DARK)
  ui.label("HOP", 200, 34, 240, 48, WHITE, 4)
  models.draw(get_animal(animal_number), 320, 214, frames * 0.03, 2.6, 1)

  if ui.button("<", 212, 150, 28, 40) then change_animal(-1) end
  if ui.button(">", 400, 150, 28, 40) then change_animal(1) end

  ui.label(animal.name:sub(1, 1):upper() .. animal.name:sub(2), 200, 238, 240, 16, WHITE)
  ui.label("Best: " .. best, 200, 254, 240, 16, 2)

  if ui.button("Play", 216, 276, 208, 28, { color = PLAY_COLOR }) then start_game() end
  if ui.button("Exit", 216, 308, 208, 20) then exit() end
end

local DEATH_TITLES = { hit = "Splat!", water = "Splash!", slow = "Too slow!" }

local function draw_result()
  fillrect(200, 16, 240, 96, DARK)
  ui.label(DEATH_TITLES[player.death], 200, 24, 240, 28, 6, 2)
  ui.label(is_record and "New record: " .. best or "Best: " .. best, 200, 60, 240, 16, WHITE)
  ui.label("Enter: again   Esc: menu", 200, 86, 240, 16, 2)
end

function _draw()
  ui.start()
  draw_world()

  if is_in_menu then
    draw_menu()
    return
  end

  draw_outlined(tostring(score), 14, 10, 3)

  if score == 0 and not player.death then
    ui.label("Arrow keys: hop", 0, 330, SCREEN_WIDTH, 20, WHITE)
  end

  if player.death and player.dead_frames > DEAD_FRAMES then
    draw_result()
  end
end