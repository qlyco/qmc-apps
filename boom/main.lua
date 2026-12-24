local controls = include("controls.lua")
local level = include("level.lua")
local enemies = include("enemies.lua")
local weapons = include("weapons.lua")
local drops = include("drops.lua")
local sparks = include("sparks.lua")

local THEMES = {
  include("themes/graveyard.lua"),
  include("themes/dungeon.lua"),
  include("themes/mars.lua"),
  include("themes/arena.lua"),
}

local FOLDER = appdir()
local SAVE_FILE = "/home/boom.json"

local WIDTH = 320
local HEIGHT = 240
local BAR_HEIGHT = 28
local BAR_STEP = 80
local SHOVEL_BAR_WIDTH = 40

local SPEED = 0.1
local TURN_SPEED = 0.042
local EASE = 0.25
local RADIUS = 0.4
local EYE_HEIGHT = 1.45
local FALLEN_HEIGHT = 0.4
local FALLEN_LOOK = -0.4
local FALLEN_TILT = 0.5
local STEP = 2.6

local FULL_HEALTH = 100
local LOW_HEALTH = 30
local LABEL_FRAMES = 90
local HURT_FRAMES = 14
local FALL_FRAMES = 45

local BLACK = 0
local GRAY = 22
local WHITE = 23
local RED = 6
local YELLOW = 14
local BAR_COLOR = 1

-- The light of a theme changes all colors but these, for drops, lamps, text and the moon.
local BRIGHT_COLORS = {
  [5] = true, [6] = true, [7] = true, [13] = true, [14] = true, [15] = true, [22] = true, [23] = true,
}
local GRAY_LIGHT = { 150, 156, 176 }
local WHITE_LIGHT = { 240, 240, 230 }
local HURT_COLOR = { 200, 20, 20 }

local day_colors = {}
local player, seconds_frames, kills, hurt_frames, fallen_frames, label, label_frames
local theme_number = 1
local saved = { theme = THEMES[1].name, records = {} }
local is_in_menu = true
local menu_angle = 0

local hurt_sound = loadsound("saw")
hurt_sound.decay = 0.2
hurt_sound.sustain = 0

local function set_colors(hurt)
  local light = THEMES[theme_number].light

  for number, color in day_colors do
    local mixed = {}

    for i = 1, 3 do
      local shade = BRIGHT_COLORS[number] and color[i] or color[i] * light[i]
      mixed[i] = shade + (HURT_COLOR[i] - shade) * hurt
    end

    palette(number, mixed[1], mixed[2], mixed[3])
  end
end

local function load_saved()
  local content = fetch(SAVE_FILE)

  if content then
    saved = fromjson(content)
  end

  for number, theme in THEMES do
    if theme.name == saved.theme then
      theme_number = number
    end
  end
end

local function save()
  store(SAVE_FILE, tojson(saved))
end

local function find_record()
  return saved.records[THEMES[theme_number].name] or { seconds = 0, kills = 0 }
end

local function save_record()
  local seconds = seconds_frames // 60

  if seconds > find_record().seconds then
    saved.records[THEMES[theme_number].name] = { seconds = seconds, kills = kills }
    save()
  end
end

local function start_game()
  player = { angle = 0, speed = 0, side_speed = 0, turn = 0, walked = 0, health = FULL_HEALTH }
  player.x, player.z = level.start.x, level.start.z
  seconds_frames, kills, hurt_frames, fallen_frames = 0, 0, 0, 0
  label, label_frames = "", 0
  weapons.reset()
  enemies.clear()
  drops.clear()
  sparks.clear()
  set_colors(0)
end

local function hurt_player(damage)
  if player.health <= 0 then
    return
  end

  player.health = math.max(0, player.health - damage)
  hurt_frames = HURT_FRAMES
  playsound(hurt_sound, 1, -14, 0.5)

  if player.health == 0 then
    save_record()
  end
end

local function move_player()
  local walk = controls.walk()
  local side = controls.sidestep()
  local turn = controls.turn()
  local forward_x, forward_z = math.sin(player.angle), math.cos(player.angle)

  player.speed += (walk * SPEED - player.speed) * EASE
  player.side_speed += (side * SPEED - player.side_speed) * EASE
  player.turn += (turn * TURN_SPEED - player.turn) * EASE
  player.angle += player.turn + controls.look()
  player.walked += math.max(math.abs(player.speed), math.abs(player.side_speed))

  player.x, player.z = level.push_out(
    player.x + forward_x * player.speed + forward_z * player.side_speed,
    player.z + forward_z * player.speed - forward_x * player.side_speed,
    RADIUS
  )
end

local function show_theme(number)
  theme_number = number

  -- Models take the closest colors of the current palette.
  palette()
  level.load(FOLDER, THEMES[number])
  enemies.load(FOLDER, THEMES[number].enemy)
  start_game()
end

function _init()
  for number = 0, 31 do
    day_colors[number] = { palette(number) }
  end

  day_colors[GRAY], day_colors[WHITE] = GRAY_LIGHT, WHITE_LIGHT

  weapons.load(FOLDER)
  drops.load(FOLDER)
  load_saved()
  show_theme(theme_number)
end

local function update_game()
  if player.health > 0 then
    seconds_frames += 1
    label_frames = math.max(0, label_frames - 1)
    move_player()

    for _, enemy in weapons.update(player) do
      kills += 1
      drops.add(enemy.x, enemy.z)
    end

    local new_label = drops.update(player)

    if new_label then
      label, label_frames = new_label, LABEL_FRAMES
    end
  else
    fallen_frames += 1

    if fallen_frames > FALL_FRAMES and keyp("enter") then
      start_game()
    end
  end

  enemies.update(player, seconds_frames / 60, hurt_player)
  sparks.update()

  if hurt_frames > 0 then
    hurt_frames -= 1
    set_colors(hurt_frames / HURT_FRAMES * 0.6)
  end
end

local function update_menu()
  menu_angle += 0.003

  if btnp(0) or keyp("a") then
    show_theme((theme_number - 2) % #THEMES + 1)
  elseif btnp(1) or keyp("d") then
    show_theme(theme_number % #THEMES + 1)
  elseif keyp("enter") or btnp(4) then
    is_in_menu = false
    mouselock()
    saved.theme = THEMES[theme_number].name
    save()
  end
end

function _update()
  if keyp("escape") then
    if is_in_menu then
      exit()
    end

    is_in_menu = true
    mouseunlock()
    start_game()
  elseif is_in_menu then
    update_menu()
  else
    update_game()
  end
end

local function format_time(seconds)
  return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function draw_centered(label, y, color, scale)
  local x = (WIDTH - #label * 8 * scale) / 2

  for side_x = -1, 1 do
    for side_y = -1, 1 do
      text(label, x + side_x * scale, y + side_y * scale, BLACK, scale)
    end
  end

  text(label, x, y, color, scale)
end

local function draw_bar()
  local top = HEIGHT - BAR_HEIGHT

  fillrect(0, top, WIDTH, BAR_HEIGHT, BAR_COLOR)
  fillrect(0, top, WIDTH, 1, GRAY)

  local ammo = weapons.ammo()
  local parts = {
    { name = "HEALTH", value = player.health, is_low = player.health <= LOW_HEALTH },
    { name = "AMMO", value = ammo, is_low = ammo == 0 },
    { name = "KILLS", value = kills },
    { name = "TIME", value = format_time(seconds_frames // 60) },
  }

  for i, part in parts do
    local x = 16 + (i - 1) * BAR_STEP

    text(part.name, x, top + 2, WHITE)
    text(tostring(part.value), x, top + 14, part.is_low and RED or YELLOW)
  end
end

local function draw_shovel_bar()
  local progress = weapons.shovel_progress()

  if progress < 1 then
    fillrect((WIDTH - SHOVEL_BAR_WIDTH) / 2, HEIGHT / 2 + 12, SHOVEL_BAR_WIDTH * progress, 2, GRAY)
  end
end

local function draw_view()
  local fall = math.min(fallen_frames / FALL_FRAMES, 1) ^ 2
  local bounce = math.abs(math.sin(player.walked * STEP / 2)) * 0.05
  local height = EYE_HEIGHT + bounce + (FALLEN_HEIGHT - EYE_HEIGHT) * fall
  local angle = is_in_menu and menu_angle or player.angle

  camera3d(player.x, height, player.z, FALLEN_LOOK * fall, angle, FALLEN_TILT * fall)
  level.draw(player.x, player.z, angle)
  enemies.draw(player.x, player.z)
  drops.draw()
  sparks.draw()
  level.draw_fog()
  drops.draw_beams()
end

local function draw_record(y)
  local record = find_record()

  if record.seconds > 0 then
    draw_centered("Best: " .. format_time(record.seconds) .. ", " .. record.kills .. " kills", y, WHITE, 1)
  end
end

local function draw_menu()
  draw_centered("BOOM", 24, RED, 7)
  draw_centered("< " .. THEMES[theme_number].name .. " >", 122, YELLOW, 2)
  draw_record(150)
  draw_centered("Enter: start", 170, WHITE, 1)
  draw_centered("WASD, mouse: move, turn", 196, WHITE, 1)
  draw_centered("Click: shoot, hit   Wheel: swap", 209, WHITE, 1)
  draw_centered("or arrows  Z: shoot  V: hit  X: swap", 222, WHITE, 1)
end

function _draw()
  draw_view()

  if is_in_menu then
    draw_menu()
    return
  end

  if player.health > 0 then
    weapons.draw(player)
    fillrect(WIDTH / 2 - 1, HEIGHT / 2 - 1, 2, 2, WHITE)
    draw_shovel_bar()
  end

  draw_bar()

  if label_frames > 0 then
    draw_centered(label, 194, WHITE, 1)
  end

  if fallen_frames > FALL_FRAMES then
    draw_centered("YOU DIED", 50, RED, 4)
    draw_record(110)
    draw_centered("Enter: play again", 130, YELLOW, 2)
  end
end
