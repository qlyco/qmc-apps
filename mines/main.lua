local ui = include("ui.lua")

local COLUMNS = 24
local ROWS = 12
local MINES = 45
local CELL = 25
local LEFT = 20
local TOP = 46
local RIGHT_BUTTON = 2
local FRAMES_PER_SECOND = 60

local BACKGROUND_COLOR = 0
local CLOSED_COLOR = 25
local OPEN_COLOR = 1
local MINE_COLOR = 5
local FLAG_COLOR = 14
local TEXT_COLOR = 3
local FLASH_FRAMES = 60
local LOSE_FLASH = { 230, 50, 50 }
local WIN_FLASH = { 120, 255, 120 }
local NUMBER_COLORS = { 27, 18, 7, 30, 11, 22, 15, 3 }

local FLAG_NOTE = 12
local BOOM_NOTE = -12
local WIN_NOTES = { 0, 4, 7, 12 }
local WIN_VOLUME = 0.4

local open_sound = loadsound("hat")

local flag_sound = loadsound("square")
flag_sound.decay = 0.06
flag_sound.sustain = 0

local boom_sound = loadsound("noise")
boom_sound.decay = 0.8
boom_sound.sustain = 0

local win_sound = loadsound("triangle")
win_sound.decay = 1
win_sound.sustain = 0

local cells, open_count, flag_count, frames
local has_started, is_over, has_won
local is_flag_mode = false
local normal_closed_color = { palette(CLOSED_COLOR) }
local flash_frames = 0

local function get_cell(column, row)
  if column < 0 or row < 0 or column >= COLUMNS or row >= ROWS then
    return nil
  end

  return cells[row * COLUMNS + column + 1]
end

local function neighbors(cell)
  local found = {}

  for y = cell.row - 1, cell.row + 1 do
    for x = cell.column - 1, cell.column + 1 do
      local neighbor = get_cell(x, y)

      if neighbor and neighbor ~= cell then
        table.insert(found, neighbor)
      end
    end
  end

  return found
end

local function flash_closed_cells()
  local flash_color = has_won and WIN_FLASH or LOSE_FLASH
  local amount = flash_frames / FLASH_FRAMES
  local parts = {}

  for i, part in normal_closed_color do
    parts[i] = part + (flash_color[i] - part) * amount
  end

  palette(CLOSED_COLOR, parts[1], parts[2], parts[3])
end

local function restart()
  cells = {}
  open_count = 0
  flag_count = 0
  frames = 0
  has_started = false
  is_over = false
  has_won = false
  flash_frames = 0

  for row = 0, ROWS - 1 do
    for column = 0, COLUMNS - 1 do
      table.insert(cells, { column = column, row = row, number = 0 })
    end
  end
end

local function place_mines_away_from(first_cell)
  local safe_cells = neighbors(first_cell)
  local placed = 0

  table.insert(safe_cells, first_cell)

  while placed < MINES do
    local cell = cells[math.random(#cells)]

    if not cell.is_mine and not table.find(safe_cells, cell) then
      cell.is_mine = true
      placed += 1

      for _, neighbor in neighbors(cell) do
        neighbor.number += 1
      end
    end
  end
end

local function open_cell(first_cell)
  if first_cell.is_open or first_cell.is_flagged then
    return
  end

  if not has_started then
    has_started = true
    place_mines_away_from(first_cell)
  end

  if first_cell.is_mine then
    is_over = true
    flash_frames = FLASH_FRAMES
    playsound(boom_sound, nil, BOOM_NOTE)
    return
  end

  playsound(open_sound)

  local cells_to_open = { first_cell }

  while #cells_to_open > 0 do
    local cell = table.remove(cells_to_open)

    if not cell.is_open and not cell.is_flagged then
      cell.is_open = true
      open_count += 1

      local has_no_mines_around = cell.number == 0

      if has_no_mines_around then
        for _, neighbor in neighbors(cell) do
          table.insert(cells_to_open, neighbor)
        end
      end
    end
  end

  if open_count == COLUMNS * ROWS - MINES then
    is_over = true
    has_won = true
    flash_frames = FLASH_FRAMES

    for i, note in WIN_NOTES do
      playsound(win_sound, i - 1, note, WIN_VOLUME)
    end
  end
end

local function toggle_flag(cell)
  if not cell.is_open then
    cell.is_flagged = not cell.is_flagged
    flag_count += cell.is_flagged and 1 or -1
    playsound(flag_sound, nil, FLAG_NOTE)
  end
end

local function draw_cell(cell)
  local x = LEFT + cell.column * CELL
  local y = TOP + cell.row * CELL
  local size = CELL - 1

  fillrect(x, y, size, size, cell.is_open and OPEN_COLOR or CLOSED_COLOR)

  if is_over and cell.is_mine and not has_won then
    fillrect(x, y, size, size, MINE_COLOR)
    fillcircle(x + 12, y + 12, 6, BACKGROUND_COLOR)
  elseif cell.is_flagged then
    fillrect(x + 8, y + 5, 2, 15, TEXT_COLOR)
    fillrect(x + 10, y + 5, 8, 7, FLAG_COLOR)
  elseif cell.is_open and cell.number > 0 then
    ui.label(tostring(cell.number), x, y, CELL, CELL, NUMBER_COLORS[cell.number])
  end
end

local function use_cell(cell)
  local x = LEFT + cell.column * CELL
  local y = TOP + cell.row * CELL

  if ui.pressed(x, y, CELL, CELL, RIGHT_BUTTON) then
    toggle_flag(cell)
  elseif ui.pressed(x, y, CELL, CELL) then
    if is_flag_mode then
      toggle_flag(cell)
    else
      open_cell(cell)
    end
  end
end

restart()

function _update()
  if keyp("escape") then exit() end
  if keyp("f") then is_flag_mode = not is_flag_mode end

  flash_frames = math.max(0, flash_frames - 1)
  flash_closed_cells()

  if has_started and not is_over then
    frames += 1
  end
end

function _draw()
  clear(BACKGROUND_COLOR)
  ui.start()

  if ui.button("New game", LEFT, 10, 90, 26) then
    restart()
  end

  if ui.button("Flag (F)", LEFT + 98, 10, 90, 26, { is_selected = is_flag_mode }) then
    is_flag_mode = not is_flag_mode
  end

  text("Mines left: " .. MINES - flag_count, 230, 17, TEXT_COLOR)
  text("Time: " .. frames // FRAMES_PER_SECOND, 360, 17, TEXT_COLOR)

  if is_over then
    text(has_won and "You won!" or "Boom! Try again", 460, 17, has_won and 18 or 6)
  end

  for _, cell in cells do
    if not is_over then
      use_cell(cell)
    end

    draw_cell(cell)
  end
end
