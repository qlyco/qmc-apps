-- The hill: everything that stands on the snow. It grows while the player gets closer.
local TILE = 32
local PIXEL_SIZE = 2
local VIEW_TOP = 150
local HORIZON = -2850
local ZOOM = 0.5
local VIEW_DISTANCE = (VIEW_TOP - HORIZON) / ZOOM
local FARTHEST = 330
local CLOSEST = 500
local VIEW_WIDTH = 1500

local FOG_COLOR = 23
local FOG_START = VIEW_DISTANCE + 130
local FOG_STEPS = 16
local FOG_PATTERN = {
  { 0, 8, 2, 10 },
  { 12, 4, 14, 6 },
  { 3, 11, 1, 9 },
  { 15, 7, 13, 5 },
}
local TRANSPARENT = 32
local AREA_SIZE = 160
local SCREEN_WIDTH = 640
local SCREEN_HEIGHT = 360
local GROUND_COLUMNS = 24
local GROUND_ROWS = 16
local EMPTY_START = 420
local EMPTY_BEFORE = -60
local GATE_REACH = 44
local SMALLEST_GAP = 52

local SNOW = { 0, 0, 0, 0, 0, 5 }
local SHADOW = 95
local BLUE_BANNER, RED_BANNER = 22, 34

local CABLE, HANGER, PYLON = 46, 45, 42
local MAST, MAST_FOOT = 54, 66
local CABIN = { { 55, 56 }, { 67, 68 } }
local CABLE_SHADOW, CABIN_SHADOW = 53, 74
local LIFT_REACH = 1200
local PYLON_GAP = 512
local CABIN_GAP = 400

local PINE = { sprite = 30, height = 40 }
local SMALL_PINE = { sprite = 6, height = 36 }
local BUSH = { sprite = 7, height = 26 }
local STUMP = { sprite = 47, height = 8 }
local ROCK = { sprite = 81, height = 8 }
local TWIGS = { sprite = 31, height = 6 }
local SNOWMAN = { sprite = 69, height = 24 }
local RAMP = { sprite = 36, height = 0, is_ramp = true }
local WIDE_RAMP = { wide_sprite = 62, height = 0, width = 34, is_ramp = true }

local LEFT_FLAG = { sprite = 20, height = 30 }
local RIGHT_FLAG = { sprite = 21, height = 30 }
local LEFT_SIGN = { wide_sprite = RED_BANNER, height = 24, width = 38 }
local RIGHT_SIGN = { wide_sprite = BLUE_BANNER, height = 24, width = 38 }
local LIFT_MAST = { is_mast = true, height = 100 }

local HIT_WIDTH = 13
local HIT_HEIGHT = 8

local KINDS = {
  PINE, PINE, PINE, PINE, PINE, SMALL_PINE, SMALL_PINE, SMALL_PINE, BUSH, BUSH,
  STUMP, STUMP, ROCK, ROCK, TWIGS, SNOWMAN, RAMP, WIDE_RAMP,
}

local small_sprites = loadsprites("ski.bmp", 16, 16)
local hill = { gates = {}, things = {} }
local areas = {}
local thing_count = 3
local view_x, view_y = 0, 0

-- Joins sprites into one picture, so there are no gaps when it gets bigger.
local function make_picture(lines)
  local size = small_sprites.width
  local width, height = #lines[1] * size, #lines * size
  local pixels = buffer.create(width * height)
  local from = buffer.fromstring(small_sprites.pixels)

  for row, line in lines do
    for column, number in line do
      for i = 0, size - 1 do
        local to = ((row - 1) * size + i) * width + (column - 1) * size
        buffer.copy(pixels, to, from, (number * size + i) * size, size)
      end
    end
  end

  return { width = width, height = height, pixels = buffer.tostring(pixels) }
end

local function make_line(number, count)
  return make_picture({ table.create(count, number) })
end

local snow = {}

for row = 1, GROUND_ROWS do
  snow[row] = {}

  for column = 1, GROUND_COLUMNS do
    snow[row][column] = SNOW[math.random(#SNOW)]
  end
end

local ground = make_picture(snow)
local cable = make_line(CABLE, LIFT_REACH * 2 // TILE + 2)
local cable_shadow = make_line(CABLE_SHADOW, LIFT_REACH * 2 // TILE + 2)
local mast = make_picture({ { PYLON }, { MAST }, { MAST }, { MAST_FOOT } })
local cabin = make_picture(CABIN)
local cabin_shadow = make_picture({ { CABIN_SHADOW, CABIN_SHADOW + 1 } })
local hanger = make_picture({ { HANGER } })
local wide_pictures = {}

for _, number in { RED_BANNER, BLUE_BANNER } do
  wide_pictures[number] = make_picture({ { number, number + 1 } })
end

local ramp_pictures = {
  [RAMP] = make_picture({ { RAMP.sprite } }),
  [WIDE_RAMP] = make_picture({ { WIDE_RAMP.wide_sprite, WIDE_RAMP.wide_sprite + 1 } }),
}

local function is_near_gate(x, y)
  for _, gate in hill.gates do
    if math.abs(gate.y - y) < AREA_SIZE and math.abs(gate.x - x) < gate.width + GATE_REACH then
      return true
    end
  end

  return false
end

local function is_near_thing(x, y)
  for _, thing in hill.things do
    if math.abs(thing.y - y) < SMALLEST_GAP and math.abs(thing.x - x) < SMALLEST_GAP then
      return true
    end
  end

  return false
end

local function fill_area(column, row)
  local count = math.random(0, thing_count)

  for _ = 1, count do
    local x = (column + math.random()) * AREA_SIZE
    local y = (row + math.random()) * AREA_SIZE

    if (y > EMPTY_START or y < EMPTY_BEFORE) and not is_near_gate(x, y) and not is_near_thing(x, y) then
      local kind = KINDS[math.random(#KINDS)]
      table.insert(hill.things, { kind = kind, x = x, y = y })
    end
  end
end

function hill.restart(most_things)
  hill.gates = {}
  hill.things = {}
  areas = {}
  thing_count = most_things
end

function hill.add_flags(gate)
  table.insert(hill.gates, gate)

  if not gate.is_finish then
    table.insert(hill.things, { kind = LEFT_FLAG, x = gate.x - gate.width, y = gate.y })
    table.insert(hill.things, { kind = RIGHT_FLAG, x = gate.x + gate.width, y = gate.y })
  end
end

function hill.add_sign(x, y, is_right)
  table.insert(hill.things, { kind = is_right and RIGHT_SIGN or LEFT_SIGN, x = x, y = y })
end

function hill.add_masts(y)
  for x = -LIFT_REACH + PYLON_GAP / 2, LIFT_REACH, PYLON_GAP do
    table.insert(hill.things, { kind = LIFT_MAST, x = x, y = y + TILE * 4 })
  end
end

function hill.is_touching(x, y, other_x, other_y, width)
  return math.abs(x - other_x) < (width or HIT_WIDTH) and math.abs(y - other_y) < HIT_HEIGHT
end

function hill.find_hit(x, y, height)
  for _, thing in hill.things do
    if height <= thing.kind.height and hill.is_touching(x, y, thing.x, thing.y, thing.kind.width) then
      return thing
    end
  end

  return nil
end

function hill.grow()
  local camera_x, camera_y = view_x - VIEW_WIDTH / 2, view_y - FARTHEST
  local first_column, last_column = camera_x // AREA_SIZE - 1, (camera_x + VIEW_WIDTH) // AREA_SIZE + 1
  local first_row, last_row = camera_y // AREA_SIZE - 1, (camera_y + FARTHEST + CLOSEST) // AREA_SIZE + 1

  for row = first_row, last_row do
    for column = first_column, last_column do
      local name = column .. ":" .. row

      if not areas[name] then
        areas[name] = true
        fill_area(column, row)
      end
    end
  end

  for _, list in { hill.things, hill.gates } do
    for i = #list, 1, -1 do
      if list[i].y < camera_y - AREA_SIZE * 2 then
        table.remove(list, i)
      end
    end
  end
end

-- The camera looks at one place on the snow, which is drawn in normal size at VIEW_TOP.
-- Rows closer to the horizon are smaller. The horizon is far above the screen, so the perspective is only slight.
local first_ground_row = 0
local fog = {}

-- Every layer covers what is farther away than itself, and a bit more of it than the layer before.
for step = 1, FOG_STEPS - 1 do
  local distance = FOG_START + (VIEW_DISTANCE + FARTHEST - FOG_START) * step / FOG_STEPS
  local height = math.max(1, math.round(HORIZON + (VIEW_TOP - HORIZON) * VIEW_DISTANCE / distance))
  local pixels = buffer.create(SCREEN_WIDTH * height)

  for row = 0, height - 1 do
    for column = 0, SCREEN_WIDTH - 1 do
      local is_fog = FOG_PATTERN[row % 4 + 1][column % 4 + 1] < step
      buffer.writeu8(pixels, row * SCREEN_WIDTH + column, is_fog and FOG_COLOR or TRANSPARENT)
    end
  end

  fog[step] = { distance = distance, width = SCREEN_WIDTH, height = height, pixels = buffer.tostring(pixels) }
  first_ground_row = height
end

function hill.look_at(x, y)
  view_x, view_y = x, y
end

function hill.project(x, y)
  local distance = VIEW_DISTANCE - (y - view_y)
  local scale = ZOOM * VIEW_DISTANCE / math.max(distance, 1)

  return SCREEN_WIDTH / 2 + (x - view_x) * scale, HORIZON + (VIEW_TOP - HORIZON) * scale / ZOOM, scale
end

-- Returns what a row of the screen shows: its place on the hill and its scale.
local function find_row(row)
  local scale = ZOOM * (row - HORIZON) / (VIEW_TOP - HORIZON)
  return view_y + VIEW_DISTANCE - VIEW_DISTANCE * ZOOM / scale, scale
end

function hill.draw_ground()
  clear(FOG_COLOR)

  for row = first_ground_row, SCREEN_HEIGHT - 1 do
    local y, scale = find_row(row)
    local step = 1 / scale / PIXEL_SIZE
    local left = view_x / PIXEL_SIZE - SCREEN_WIDTH / 2 * step

    sprline(ground, 0, 0, row, SCREEN_WIDTH - 1, row, left, y / PIXEL_SIZE, step, 0)
  end
end

-- Something that lies on the snow, like a ramp or a shadow, is drawn row by row like the snow.
local function draw_flat(picture, x, bottom)
  local top = bottom - picture.height * PIXEL_SIZE
  local left = x - picture.width * PIXEL_SIZE / 2
  local _, first_row = hill.project(x, top)
  local _, last_row = hill.project(x, bottom)

  for row = math.max(0, math.ceil(first_row)), math.min(SCREEN_HEIGHT, math.ceil(last_row)) - 1 do
    local y, scale = find_row(row)
    local from_x = math.round(SCREEN_WIDTH / 2 + (left - view_x) * scale)
    local to_x = math.round(SCREEN_WIDTH / 2 + (left - view_x) * scale + picture.width * PIXEL_SIZE * scale) - 1
    local step = picture.width / (to_x - from_x + 1)
    local picture_row = math.clamp((y - top) // PIXEL_SIZE, 0, picture.height - 1)

    sprline(picture, 0, from_x, row, to_x, row, step / 2, picture_row, step, 0)
  end
end

-- Everything that stands keeps the same size, because the difference is too small for pixel art.
-- The place of everything is where it touches the snow.
local function draw_picture(picture, number, x, y, height)
  local screen_x, screen_y, scale = hill.project(x, y)
  sprite(picture, number, screen_x - picture.width / 2, screen_y - height * scale - picture.height)
end

function hill.draw_sprite(number, x, y, height)
  if height > 0 then
    draw_picture(small_sprites, SHADOW, x, y + TILE / 2, 0)
  end

  draw_picture(small_sprites, number, x, y, height)
end

local function draw_finish(gate)
  for i = 0, 2 do
    draw_picture(wide_pictures[BLUE_BANNER], 0, gate.x - gate.width + TILE + i * TILE * 2, gate.y, 0)
    draw_picture(wide_pictures[RED_BANNER], 0, gate.x + TILE + i * TILE * 2, gate.y, 0)
  end
end

local function draw_thing(thing)
  local kind = thing.kind

  if kind.is_mast then
    draw_picture(mast, 0, thing.x, thing.y, 0)
  elseif kind.is_ramp then
    draw_flat(ramp_pictures[kind], thing.x, thing.y)
  elseif kind.wide_sprite then
    draw_picture(wide_pictures[kind.wide_sprite], 0, thing.x, thing.y, 0)
  else
    hill.draw_sprite(kind.sprite, thing.x, thing.y, 0)
  end
end

function hill.draw_lift(y, moved)
  local bottom = y + TILE * 4

  draw_flat(cable_shadow, 0, bottom + TILE)

  for i = 0, LIFT_REACH * 2 // CABIN_GAP - 1 do
    local x = (moved + i * CABIN_GAP) % (LIFT_REACH * 2) - LIFT_REACH
    draw_flat(cabin_shadow, x, bottom + TILE)
  end

  draw_picture(cable, 0, 0, bottom, TILE * 3)

  for i = 0, LIFT_REACH * 2 // CABIN_GAP - 1 do
    local x = (moved + i * CABIN_GAP) % (LIFT_REACH * 2) - LIFT_REACH

    draw_picture(hanger, 0, x, bottom, TILE * 3)
    draw_picture(cabin, 0, x, bottom, TILE)
  end
end

function hill.draw_letter(number, x, y)
  sprscale(small_sprites, number, x + TILE / 2, y + TILE / 2, PIXEL_SIZE)
end

function hill.draw_things(moving_things)
  local visible = table.clone(moving_things)

  for _, list in { hill.things, hill.gates } do
    for _, thing in list do
      if thing.y > view_y - FARTHEST and thing.y < view_y + CLOSEST then
        table.insert(visible, thing)
      end
    end
  end

  for _, layer in fog do
    table.insert(visible, { y = view_y + VIEW_DISTANCE - layer.distance, fog = layer })
  end

  table.sort(visible, function(first, second) return first.y < second.y end)

  for _, thing in visible do
    if thing.fog then
      sprite(thing.fog, 0, 0, 0)
    elseif thing.draw then
      thing.draw(thing)
    elseif thing.kind then
      draw_thing(thing)
    elseif thing.is_finish then
      draw_finish(thing)
    end
  end
end

return hill
