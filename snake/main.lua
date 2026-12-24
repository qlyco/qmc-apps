local CELL = 16
local COLUMNS = 20
local ROWS = 14
local TOP = 16
local SCREEN_WIDTH = 320
local BOX_LEFT, BOX_TOP = 50, 80
local BOX_WIDTH, BOX_HEIGHT = 220, 72
local START_DELAY = 9
local FASTEST_DELAY = 3
local POINTS_PER_SPEED = 5
local LONGEST_SNAKE = 100
local BEST_FILE = "/home/snake.txt"

local BOARD_COLOR = 16
local BODY_COLOR = 18
local HEAD_COLOR = 19
local FOOD_COLOR = 6
local TEXT_COLOR = 3

local EAT_FRAMES = 15
local CRASH_FRAMES = 45
local EAT_FLASH = { 255, 255, 255 }
local CRASH_FLASH = { 220, 40, 50 }

local EAT_NOTE = 12
local CRASH_NOTE = -12

local eat_sound = loadsound("square")
eat_sound.decay = 0.12
eat_sound.sustain = 0

local crash_sound = loadsound("noise")
crash_sound.decay = 0.6
crash_sound.sustain = 0

local normal_colors = {}
local eat_frames = 0
local crash_frames = 0
local best = 0

local snake, direction, next_direction, food, frame, score, is_over

local function is_on_snake(x, y)
  for _, part in snake do
    if part.x == x and part.y == y then
      return true
    end
  end

  return false
end

local function load_best()
  if fstat(BEST_FILE) == "file" then
    best = tonumber(fetch(BEST_FILE)) or 0
  end
end

local function add_point()
  score += 1

  if score > best then
    best = score
    store(BEST_FILE, tostring(best))
  end
end

local function place_food()
  repeat
    food = { x = math.random(0, COLUMNS - 1), y = math.random(0, ROWS - 1) }
  until not is_on_snake(food.x, food.y)
end

local function mix_with_flash(number, flash_color, amount)
  local parts = {}

  for i, part in normal_colors[number] do
    parts[i] = part + (flash_color[i] - part) * amount
  end

  palette(number, parts[1], parts[2], parts[3])
end

local function restart()
  snake = { { x = 8, y = 8 }, { x = 7, y = 8 }, { x = 6, y = 8 } }
  direction = { x = 1, y = 0 }
  next_direction = direction
  frame = 0
  score = 0
  is_over = false
  crash_frames = 0
  place_food()
end

local function turn(x, y)
  local would_turn_back = x == -direction.x and y == -direction.y

  if not would_turn_back then
    next_direction = { x = x, y = y }
  end
end

local function move()
  direction = next_direction

  local head = { x = snake[1].x + direction.x, y = snake[1].y + direction.y }
  local is_outside = head.x < 0 or head.y < 0 or head.x >= COLUMNS or head.y >= ROWS

  if is_outside or is_on_snake(head.x, head.y) then
    is_over = true
    crash_frames = CRASH_FRAMES
    playsound(crash_sound, nil, CRASH_NOTE)
    return
  end

  table.insert(snake, 1, head)

  if head.x == food.x and head.y == food.y then
    add_point()
    eat_frames = EAT_FRAMES
    playsound(eat_sound, nil, EAT_NOTE)
    place_food()
  else
    table.remove(snake)
  end

  if #snake > LONGEST_SNAKE then
    table.remove(snake)
  end
end

function _init()
  for _, number in { BOARD_COLOR, BODY_COLOR, HEAD_COLOR } do
    normal_colors[number] = { palette(number) }
  end

  load_best()
  restart()
end

function _update()
  eat_frames = math.max(0, eat_frames - 1)
  crash_frames = math.max(0, crash_frames - 1)

  mix_with_flash(BODY_COLOR, EAT_FLASH, eat_frames / EAT_FRAMES)
  mix_with_flash(HEAD_COLOR, EAT_FLASH, eat_frames / EAT_FRAMES)
  mix_with_flash(BOARD_COLOR, CRASH_FLASH, crash_frames / CRASH_FRAMES)

  if keyp("escape") then
    exit()
  end

  if is_over then
    if keyp("enter") then
      restart()
    end

    return
  end

  if btnp(0) then turn(-1, 0) end
  if btnp(1) then turn(1, 0) end
  if btnp(2) then turn(0, -1) end
  if btnp(3) then turn(0, 1) end

  frame += 1

  local delay = math.max(FASTEST_DELAY, START_DELAY - score // POINTS_PER_SPEED)

  if frame % delay == 0 then
    move()
  end
end

function _draw()
  clear(0)
  text("SCORE " .. score, 4, 2, TEXT_COLOR)
  text("BEST " .. best, SCREEN_WIDTH - 4 - #("BEST " .. best) * 8, 2, TEXT_COLOR)
  fillrect(0, TOP, COLUMNS * CELL, ROWS * CELL, BOARD_COLOR)
  fillcircle(food.x * CELL + CELL / 2, TOP + food.y * CELL + CELL / 2, 6, FOOD_COLOR)

  for i, part in snake do
    local part_color = i == 1 and HEAD_COLOR or BODY_COLOR
    fillrect(part.x * CELL + 1, TOP + part.y * CELL + 1, CELL - 2, CELL - 2, part_color)
  end

  if is_over then
    fillrect(BOX_LEFT, BOX_TOP, BOX_WIDTH, BOX_HEIGHT, 0)
    rect(BOX_LEFT, BOX_TOP, BOX_WIDTH, BOX_HEIGHT, TEXT_COLOR)
    text("GAME OVER", BOX_LEFT + 38, BOX_TOP + 14, FOOD_COLOR, 2)
    text("Press Enter to play again", BOX_LEFT + 10, BOX_TOP + 48, TEXT_COLOR)
  end
end
