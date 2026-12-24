local ui = include("ui.lua")
local hill = include("hill.lua")

local SCREEN_WIDTH = 640
local SCREEN_HEIGHT = 360
local RESULT_TOP = 160
local PIXELS_PER_METER = 10
local FRAMES_PER_SECOND = 60
local RECORDS_FILE = "/home/ski.txt"

local SPEED = 5
local TUCK_SPEED = 7
local BRAKE_SPEED = 1
local KMH_PER_SPEED = 12
local BOOST_SPEED = 5 / KMH_PER_SPEED
local HURT_SPEED = 1
local PUSH = 0.035
local BOOST_FRAMES = 120
local HURT_FRAMES = 60
local TURN = 0.06
local TUCK_TURN = 0.03
local WIDEST_TURN = 1.3
local STRAIGHTEN = 0.97

local HOP = 2
local JUMP = 3
local GRAVITY = 0.18

local MONSTER_METERS = 1500
local MONSTER_PAUSE = 800
local MONSTER_SPEED = 6.6
local MONSTER_FASTER = 0.15
local MONSTER_FASTEST = 7.2
local MONSTER_START = 400
local MONSTER_LOST = 640
local MONSTER_REACH = 16
local EAT_FRAMES = 90

local OTHER_SPEED = 2.5
local OTHER_CHANCE = 0.006

local GATE_WIDTH = 56
local FIRST_GATE = 500
local GATES_AHEAD = 1500
local SIGN_PLACE = 0.35
local MISS_FRAMES = 5 * FRAMES_PER_SECOND
local FINISH_WIDTH = 192
local START_Y = 200
local LIFT_Y = START_Y - 110
local TRACK_COUNT = 160

local PLAYER, PLAYER_POLES = 70, 71
local OTHER, OTHER_POLES = 82, 83
local MONSTER, MONSTER_STEP, MONSTER_HAPPY = 78, 79, 80
local LETTER_A = 96

local DARK = 4
local WHITE = 3
local TRACK_COLOR = 27
local BUTTON_COLOR = 26
local GOOD_COLOR = 17
local BAD_COLOR = 6

-- The real colors of the sprites. They come back to normal when the program ends.
palette(2, 139, 155, 180)
palette(3, 255, 255, 255)
palette(4, 63, 38, 49)
palette(6, 232, 69, 55)
palette(7, 192, 203, 220)
palette(15, 238, 248, 254)
palette(21, 0, 154, 220)
palette(22, 0, 198, 244)
palette(23, 207, 231, 247)
palette(27, 183, 210, 235)
palette(31, 255, 112, 109)

local MODES = {
  {
    name = "Free skiing", help = "Ski as far as you can. Flags make you faster. Something lives on this hill.",
    things = 2, gate_steps = { 450, 800 }, gate_reach = 180,
  },
  {
    name = "Slalom", help = "Go between the flags. A missed gate costs 5 seconds.",
    things = 1, gate_steps = { 340, 340 }, gate_reach = 150, length = 9000, is_slalom = true,
  },
  {
    name = "Race", help = "Reach the finish as fast as you can. Flags make you faster.",
    things = 3, gate_steps = { 500, 900 }, gate_reach = 180, length = 12000,
  },
}
local EXIT_NAME = "Exit"

local function make_sound(name, decay)
  local sound = loadsound(name)

  sound.decay = decay
  sound.sustain = 0

  return sound
end

local wind = loadsound("noise")
wind.priority = 2

local beep = make_sound("square", 0.12)
local low_beep = make_sound("saw", 0.35)
local crash_sound = make_sound("noise", 0.5)
local chord = make_sound("triangle", 1)
local WIN_NOTES = { 0, 4, 7 }

local records = {}
local mode = MODES[1]
local selected = 1
local is_in_menu = true
local is_over = false
local is_record = false
local frames = 0
local menu_y = 0
local message, message_frames, message_color = "", 0, DARK

local player = {}
local tracks = {}
local others = {}
local monster = nil
local monster_count = 0
local monster_meters = MONSTER_METERS
local last_gate = nil
local has_finish = false

local function say(text_to_show, text_color)
  message = text_to_show
  message_frames = FRAMES_PER_SECOND
  message_color = text_color
end

local function load_records()
  if fstat(RECORDS_FILE) == "file" then
    for i, number in fetch(RECORDS_FILE):split("\n") do
      records[i] = tonumber(number)
    end
  end
end

local function store_records()
  local lines = {}

  for i in MODES do
    lines[i] = tostring(records[i] or "")
  end

  store(RECORDS_FILE, table.concat(lines, "\n"))
end

local function get_meters()
  return math.max(0, player.y - START_Y) // PIXELS_PER_METER
end

local function show_result(result)
  if mode == MODES[1] then
    return result .. " m"
  end

  return string.format("%.2f s", result / FRAMES_PER_SECOND)
end

local function finish()
  local number = table.find(MODES, mode) or 1
  local is_free = number == 1
  local result = is_free and get_meters() or frames
  local best = records[number]

  stopsound(0)
  is_over = true
  is_record = best == nil or (is_free and result > best) or (not is_free and result < best)

  if is_record then
    records[number] = result
    store_records()
  end
end

local function win()
  finish()

  for i, note in WIN_NOTES do
    playsound(chord, i, note, 0.5)
  end
end

local function add_sign(from, to)
  if math.abs(to.x - from.x) > GATE_WIDTH then
    local y = from.y + (to.y - from.y) * SIGN_PLACE
    local is_right = to.x > from.x

    -- The sign stands on the other side, so the way to the next flags is free.
    hill.add_sign(from.x + (is_right and -GATE_WIDTH or GATE_WIDTH), y, is_right)
  end
end

local function add_gate()
  local x, y = 0, START_Y + FIRST_GATE

  if last_gate then
    x = last_gate.x + math.random(-mode.gate_reach, mode.gate_reach)
    y = last_gate.y + math.random(mode.gate_steps[1], mode.gate_steps[2])
  end

  has_finish = mode.length ~= nil and y >= START_Y + mode.length

  local gate = { x = x, y = y, width = has_finish and FINISH_WIDTH or GATE_WIDTH, is_finish = has_finish }

  if last_gate then
    add_sign(last_gate, gate)
  end

  hill.add_flags(gate)
  last_gate = gate
end

local function add_gates()
  while not has_finish and (last_gate == nil or last_gate.y < player.y + GATES_AHEAD) do
    add_gate()
  end
end

local function is_flickering(hurt_frames)
  return hurt_frames // 4 % 2 == 1
end

local function draw_player()
  if player.is_eaten or is_flickering(player.hurt_frames) then
    return
  end

  local is_fast = player.height > 0 or player.is_tucking or player.boost_frames > 0

  hill.draw_sprite(is_fast and PLAYER_POLES or PLAYER, player.x, player.y, player.height)
end

local function start_game()
  is_in_menu = false
  is_over = false
  frames = 0
  message_frames = 0
  monster = nil
  monster_count = 0
  monster_meters = MONSTER_METERS
  last_gate = nil
  has_finish = false
  tracks = {}
  others = {}
  player = {
    x = 0, y = START_Y, height = 0, climb = 0, speed = 0, turn = 0,
    is_tucking = false, hurt_frames = 0, boost_frames = 0, draw = draw_player,
  }
  hill.restart(mode.things)
  hill.add_masts(LIFT_Y)
  add_gates()
  playsound(wind, 0, -6)
end

local function open_menu()
  is_in_menu = true
  hill.restart(MODES[1].things)
  menu_y = 0
  stopsound()
end

local function get_hurt()
  player.hurt_frames = HURT_FRAMES
  player.boost_frames = 0
  player.speed = HURT_SPEED
  message_frames = 0
  playsound(crash_sound, 1, -12)
end

local function jump(climb)
  player.climb = climb
  player.height = climb
  playsound(beep, 1, 0, 0.6)
end

local function turn_and_push()
  local turn_speed = player.is_tucking and TUCK_TURN or TURN
  local fastest = player.is_tucking and TUCK_SPEED or SPEED

  if player.boost_frames > 0 then
    fastest += BOOST_SPEED
  end

  if btn(2) then
    fastest = BRAKE_SPEED
  end

  if btn(0) then
    player.turn -= turn_speed
  elseif btn(1) then
    player.turn += turn_speed
  else
    player.turn *= STRAIGHTEN
  end

  player.turn = math.clamp(player.turn, -WIDEST_TURN, WIDEST_TURN)
  player.speed += (fastest * math.sqrt(math.cos(player.turn)) - player.speed) * PUSH

  if keyp("space") or btnp(4) then
    jump(HOP)
  end
end

local function fly()
  player.height += player.climb
  player.climb -= GRAVITY

  if player.height <= 0 then
    player.height = 0
    player.climb = 0
  end
end

local function hit_things()
  local thing = hill.find_hit(player.x, player.y, player.height)

  if thing == nil or player.hurt_frames > 0 then
    return
  end

  if thing.kind.is_ramp then
    jump(JUMP + player.speed * 0.3)
  else
    get_hurt()
  end
end

-- Slow while flickering, and then back to the normal speed at once.
local function recover()
  if player.hurt_frames > 0 then
    player.hurt_frames -= 1
    player.speed = player.hurt_frames > 0 and HURT_SPEED or SPEED
  end
end

local function pass_gate(gate)
  if gate.is_finish then
    win()
  elseif player.hurt_frames > 0 then
    return
  elseif math.abs(player.x - gate.x) < gate.width then
    player.boost_frames = BOOST_FRAMES
    playsound(beep, 2, 12)
    say("Faster!", GOOD_COLOR)
  elseif mode.is_slalom then
    frames += MISS_FRAMES
    playsound(low_beep, 2, -12)
    say("Missed! +5 s", BAD_COLOR)
  end
end

local function pass_gates(old_y)
  for _, gate in hill.gates do
    if old_y < gate.y and player.y >= gate.y then
      pass_gate(gate)
    end
  end
end

local function move_player()
  player.is_tucking = btn(3)
  player.boost_frames = math.max(0, player.boost_frames - 1)

  if player.height > 0 then
    fly()
  else
    turn_and_push()
  end

  recover()

  local old_y = player.y

  player.x += math.sin(player.turn) * player.speed
  player.y += math.cos(player.turn) * player.speed

  if player.height == 0 then
    table.insert(tracks, { x = player.x, y = player.y })
  end

  if #tracks > TRACK_COUNT then
    table.remove(tracks, 1)
  end

  hit_things()
  pass_gates(old_y)
end

local function draw_other(other)
  if not is_flickering(other.hurt_frames) then
    hill.draw_sprite(frames // 20 % 2 == 0 and OTHER or OTHER_POLES, other.x, other.y, 0)
  end
end

local function add_other()
  local x = player.x + math.random(-SCREEN_WIDTH, SCREEN_WIDTH)

  table.insert(others, {
    x = x, y = player.y + SCREEN_HEIGHT * 1.5, turn = math.random() * 6,
    speed = OTHER_SPEED, hurt_frames = 0, draw = draw_other,
  })
end

local function hurt_other(other)
  other.hurt_frames = HURT_FRAMES
  other.speed = HURT_SPEED
end

local function move_other(other)
  other.turn += 0.03
  other.x += math.sin(other.turn) * other.speed / OTHER_SPEED
  other.y += other.speed

  if other.hurt_frames > 0 then
    other.hurt_frames -= 1
    other.speed = other.hurt_frames > 0 and HURT_SPEED or OTHER_SPEED
    return
  end

  local thing = hill.find_hit(other.x, other.y, 0)
  local is_hit = player.height < 20 and hill.is_touching(player.x, player.y, other.x, other.y)

  if is_hit and player.hurt_frames == 0 then
    hurt_other(other)
    get_hurt()
  elseif thing and not thing.kind.is_ramp then
    hurt_other(other)
  end
end

local function move_others()
  if not mode.is_slalom and math.random() < OTHER_CHANCE and player.speed > OTHER_SPEED then
    add_other()
  end

  for i = #others, 1, -1 do
    move_other(others[i])

    if others[i].y < player.y - SCREEN_HEIGHT then
      table.remove(others, i)
    end
  end
end

local function draw_monster(shown)
  local step = frames // 8 % 2 == 0 and MONSTER or MONSTER_STEP
  hill.draw_sprite(player.is_eaten and MONSTER_HAPPY or step, shown.x, shown.y, 0)
end

local function move_monster()
  if monster == nil then
    if get_meters() > monster_meters then
      monster_count += 1
      monster = { x = player.x + math.random(-200, 200), y = player.y - MONSTER_START, draw = draw_monster }
      playsound(low_beep, 2, -24)
      say("Something is behind you!", BAD_COLOR)
    end

    return
  end

  local distance_x, distance_y = player.x - monster.x, player.y - monster.y
  local distance = math.sqrt(distance_x ^ 2 + distance_y ^ 2)
  local speed = math.min(MONSTER_SPEED + (monster_count - 1) * MONSTER_FASTER, MONSTER_FASTEST)

  if distance > MONSTER_LOST then
    monster = nil
    monster_meters = get_meters() + MONSTER_PAUSE
    say("You got away!", GOOD_COLOR)
  elseif distance < MONSTER_REACH then
    if player.height < 20 then
      player.is_eaten = true
      player.eaten_frames = EAT_FRAMES
      stopsound(0)
      playsound(crash_sound, 1, -24)
    end
  else
    monster.x += distance_x / distance * speed
    monster.y += distance_y / distance * speed
  end
end

local function update_game()
  message_frames = math.max(0, message_frames - 1)

  if keyp("escape") then
    open_menu()
    return
  end

  if is_over then
    if keyp("enter") then
      start_game()
    end

    return
  end

  frames += 1

  if player.is_eaten then
    player.eaten_frames -= 1

    if player.eaten_frames == 0 then
      finish()
    end

    return
  end

  add_gates()
  move_player()

  if not is_over then
    move_others()

    if mode == MODES[1] then
      move_monster()
    end
  end

  volume(player.height > 0 and 0 or player.speed / TUCK_SPEED * 0.25, 0)
  hill.look_at(player.x, player.y)
  hill.grow()
end

local function choose(number)
  if number > #MODES then
    exit()
  end

  mode = MODES[number]
  start_game()
end

local function update_menu()
  menu_y += 1
  hill.look_at(0, menu_y)
  hill.grow()

  if btnp(2) then selected = math.max(1, selected - 1) end
  if btnp(3) then selected = math.min(#MODES + 1, selected + 1) end
  if keyp("enter") then choose(selected) end
  if keyp("escape") then exit() end
end

function _init()
  load_records()
  open_menu()
end

function _update()
  if is_in_menu then update_menu() else update_game() end
end

local function draw_big_text(letters, x, y)
  for i = 1, #letters do
    hill.draw_letter(LETTER_A + letters:byte(i) - string.byte("A"), x + (i - 1) * 30, y)
  end
end

local function draw_menu()
  hill.draw_ground()
  hill.draw_things({})

  fillrect(170, 40, 300, 280, WHITE)
  rect(170, 40, 300, 280, DARK)
  draw_big_text("SKI", 275, 56)

  for i = 1, #MODES + 1 do
    local item = MODES[i]
    local y = 104 + (i - 1) * 42
    local options = { color = i == selected and BUTTON_COLOR or DARK, is_selected = i == selected }

    if ui.button(item and item.name or EXIT_NAME, 190, y, 260, 32, options) then
      selected = i
      choose(i)
      return
    end
  end

  local item = MODES[selected]
  local best = records[selected]

  if item then
    mode = item
    ui.label(best and "Best: " .. show_result(best) or "No record yet", 170, 278, 300, 12, DARK)
    ui.label("Arrows and Enter, or the mouse", 170, 298, 300, 12, 2)
    fillrect(0, 340, SCREEN_WIDTH, 20, DARK)
    ui.label(item.help, 0, 340, SCREEN_WIDTH, 20, WHITE)
  end
end

local function draw_track(from, to, side)
  local from_x, from_y = hill.project(from.x + side, from.y - 2)
  local to_x, to_y = hill.project(to.x + side, to.y - 2)

  line(from_x, from_y, to_x, to_y, TRACK_COLOR)
end

local function draw_tracks()
  for i = 2, #tracks do
    local from, to = tracks[i - 1], tracks[i]

    if to.y - from.y < TUCK_SPEED * 3 then
      draw_track(from, to, -5)
      draw_track(from, to, 4)
    end
  end
end

local function draw_result()
  local number = table.find(MODES, mode) or 1
  local title = player.is_eaten and "It got you!" or "Finish!"
  local result = number == 1 and get_meters() or frames

  fillrect(190, RESULT_TOP, 260, 140, WHITE)
  rect(190, RESULT_TOP, 260, 140, DARK)
  ui.label(title, 190, RESULT_TOP + 12, 260, 30, player.is_eaten and BAD_COLOR or GOOD_COLOR, 2)
  ui.label(show_result(result), 190, RESULT_TOP + 46, 260, 30, DARK, 2)
  ui.label(is_record and "New record!" or "Best: " .. show_result(records[number]), 190, RESULT_TOP + 82, 260, 16, DARK)
  ui.label("Enter: again   Esc: menu", 190, RESULT_TOP + 112, 260, 16, 2)
end

local function draw_status()
  fillrect(0, 0, 150, 38, WHITE)
  rect(-1, -1, 152, 40, DARK)

  if mode == MODES[1] then
    text(get_meters() .. " m", 8, 6, DARK)
  else
    text(show_result(frames), 8, 6, DARK)
  end

  text(math.round(player.speed * KMH_PER_SPEED) .. " km/h", 8, 21, DARK)

  if message_frames > 0 then
    ui.label(message, 0, 60, SCREEN_WIDTH, 24, message_color, 2)
  end

  if frames < FRAMES_PER_SECOND * 5 and player.y < START_Y + SCREEN_HEIGHT * 2 then
    fillrect(0, 340, SCREEN_WIDTH, 20, DARK)
    ui.label("Left, Right: turn   Down: faster   Up: brake   Space: hop", 0, 340, SCREEN_WIDTH, 20, WHITE)
  end
end

local function draw_game()
  local moving_things = table.clone(others)

  table.insert(moving_things, player)

  if monster then
    table.insert(moving_things, monster)
  end

  hill.look_at(player.x, player.y)
  hill.draw_ground()

  if player.y < START_Y + SCREEN_HEIGHT * 2 then
    hill.draw_lift(LIFT_Y, frames)
  end

  draw_tracks()
  hill.draw_things(moving_things)
  draw_status()

  if is_over then
    draw_result()
  end
end

function _draw()
  ui.start()

  if is_in_menu then draw_menu() else draw_game() end
end
