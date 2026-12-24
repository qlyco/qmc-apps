-- Makes the lanes one after the other, and moves everything on them.
local models = include("models.lua")

local SPAN = 30
local LAST_COLUMN = 4
local OUTER_COLUMN = 11
local SAFE_ROWS = 4
local HARDEST_ROW = 150
local TRAIN_SPEED = 0.55
local TRAIN_CARS = 5
local TRAIN_CAR_LENGTH = 2
local WARNING_FRAMES = 80
local RIGHT, LEFT = math.pi / 2, -math.pi / 2

local TREE_SHADOW = 17
local ROAD_SHADOW = 0

local CARS = {
  { name = "sedan", size = 0.6, half = 0.8 },
  { name = "taxi", size = 0.6, half = 0.85 },
  { name = "police", size = 0.55, half = 0.85 },
  { name = "van", size = 0.6, half = 0.85 },
  { name = "ambulance", size = 0.6, half = 1 },
  { name = "truck", size = 0.6, half = 0.9 },
  { name = "delivery", size = 0.62, half = 1 },
  { name = "firetruck", size = 0.65, half = 1.1 },
}
local LOG_LENGTHS = { 2.2, 2.8, 3.6 }

local lanes = { LAST_COLUMN = LAST_COLUMN, WARNING_FRAMES = WARNING_FRAMES }
local cars, logs, plants, small_plants = {}, {}, {}, {}
local lily, track
local train = {}

local path_column = 0
local lane_kind = "grass"
local lanes_left = 0

function lanes.load(folder)
  local function load(name, width, height, depth)
    return models.load(folder .. "/" .. name .. ".obj", width, height, depth)
  end

  for i, car in CARS do
    local model = load(car.name, car.size)

    cars[i] = {
      half = car.half,
      [1] = models.make_picture(model, RIGHT, ROAD_SHADOW),
      [-1] = models.make_picture(model, LEFT, ROAD_SHADOW),
    }
  end

  for i, length in LOG_LENGTHS do
    logs[i] = { half = length / 2, picture = models.make_picture(load("log", length, 0.7, 1.4), 0) }
  end

  local engine, carriage = load("train", 0.75), load("carriage", 0.75)

  for _, direction in { 1, -1 } do
    train[direction] = {
      engine = models.make_picture(engine, direction == 1 and RIGHT or LEFT, ROAD_SHADOW),
      carriage = models.make_picture(carriage, direction == 1 and RIGHT or LEFT, ROAD_SHADOW),
    }
  end

  plants = {
    models.make_picture(load("tree", 1.1), 0, TREE_SHADOW),
    models.make_picture(load("tree", 1.1, 1.4), 1, TREE_SHADOW),
    models.make_picture(load("pine", 1.5, 1.2), 0, TREE_SHADOW),
    models.make_picture(load("autumn", 1.6, 1), 0, TREE_SHADOW),
  }
  small_plants = {
    models.make_picture(load("stone", 2), 0, TREE_SHADOW),
    models.make_picture(load("stump", 1.8), 0, TREE_SHADOW),
  }
  lily = models.make_picture(load("lily", 2.8, 1), 0)
  track = models.make_picture(load("track", 1, 0.6), RIGHT)
end

local function choose(list)
  return list[math.random(#list)]
end

local function random_between(low, high)
  return low + math.random() * (high - low)
end

local function choose_kind(row)
  if lane_kind ~= "grass" then
    lane_kind = "grass"
    lanes_left = math.random(1, 2)
    return
  end

  local number = math.random()

  if number < 0.5 then
    lane_kind = "road"
    lanes_left = math.random(1, row > 40 and 4 or 2)
  elseif number < 0.85 then
    lane_kind = "water"
    lanes_left = math.random(1, row > 40 and 3 or 2)
  else
    lane_kind = "rail"
    lanes_left = 1
  end
end

-- There is always a free way through the trees, because the path column never has one.
local function fill_grass(lane, row)
  local old_column = path_column

  if row > 0 then
    path_column = math.clamp(path_column + math.random(-2, 2), -LAST_COLUMN, LAST_COLUMN)
  end

  local first, last = math.min(old_column, path_column), math.max(old_column, path_column)

  for column = -OUTER_COLUMN, OUTER_COLUMN do
    local is_outside = math.abs(column) > LAST_COLUMN
    local is_path = column >= first and column <= last
    local chance = is_outside and 0.65 or (row > SAFE_ROWS and 0.28 or 0)

    if math.random() < chance and not is_path then
      local is_small = math.random() < 0.3
      lane.blocked[column] = true
      table.insert(lane.things, { x = column, half = 0.5, picture = choose(is_small and small_plants or plants) })
    end
  end
end

local function fill_road(lane, difficulty)
  local count = math.random(3, 5) + math.round(difficulty * 2)
  local gap = SPAN / count
  local kind = choose(cars)

  lane.speed = random_between(0.03, 0.055) + difficulty * 0.035

  for i = 1, count do
    local car = math.random() < 0.5 and choose(cars) or kind
    local x = -SPAN / 2 + (i + random_between(-0.15, 0.15)) * gap

    table.insert(lane.things, { x = x, half = car.half, picture = car[lane.direction] })
  end
end

local function fill_water(lane, difficulty)
  local count = math.random(5, 6)
  local gap = SPAN / count

  lane.speed = random_between(0.015, 0.03) + difficulty * 0.015

  for i = 1, count do
    local log = difficulty > 0.6 and logs[math.random(2)] or choose(logs)
    local x = -SPAN / 2 + (i + random_between(-0.1, 0.1)) * gap

    table.insert(lane.things, { x = x, half = log.half, picture = log.picture })
  end
end

local function fill_lilies(lane)
  for column = -LAST_COLUMN, LAST_COLUMN do
    if column == path_column or math.random() < 0.35 then
      table.insert(lane.things, { x = column, half = 0.5, picture = lily })
    end
  end
end

local function fill_rail(lane)
  lane.wait = math.random(60, 300)

  for column = -OUTER_COLUMN, OUTER_COLUMN do
    table.insert(lane.things, { x = column, half = 0, picture = track, is_floor = true })
  end
end

function lanes.restart(first_row)
  path_column = 0
  lane_kind = "grass"
  lanes_left = SAFE_ROWS - first_row + 1
end

function lanes.make(row)
  if lanes_left == 0 then
    choose_kind(row)
  end

  lanes_left -= 1

  local difficulty = math.clamp(row / HARDEST_ROW, 0, 1)
  local direction = math.random() < 0.5 and 1 or -1
  local lane = { kind = lane_kind, row = row, things = {}, blocked = {}, speed = 0, direction = direction, wait = 0 }

  if lane_kind == "grass" then
    fill_grass(lane, row)
  elseif lane_kind == "road" then
    fill_road(lane, difficulty)
  elseif lane_kind == "rail" then
    fill_rail(lane)
  elseif lanes_left == 0 and math.random() < 0.3 then
    fill_lilies(lane)
  else
    fill_water(lane, difficulty)
  end

  return lane
end

local function add_train(lane)
  local pictures = train[lane.direction]

  for i = 0, TRAIN_CARS - 1 do
    local x = -lane.direction * (SPAN / 2 + i * TRAIN_CAR_LENGTH)
    local picture = i == 0 and pictures.engine or pictures.carriage

    table.insert(lane.things, { x = x, half = TRAIN_CAR_LENGTH / 2, picture = picture, is_train = true })
  end
end

local function update_rail(lane)
  local has_train = false

  for i = #lane.things, 1, -1 do
    local thing = lane.things[i]

    if thing.is_train then
      has_train = true
      thing.x += lane.direction * TRAIN_SPEED

      if thing.x * lane.direction > SPAN / 2 then
        table.remove(lane.things, i)
      end
    end
  end

  if has_train then
    return
  end

  lane.wait -= 1

  if lane.wait <= 0 then
    lane.wait = math.random(200, 460)
    add_train(lane)
  end
end

function lanes.update(lane)
  if lane.kind == "rail" then
    update_rail(lane)
    return
  end

  for _, thing in lane.things do
    thing.x += lane.speed * lane.direction

    if thing.x * lane.direction > SPAN / 2 then
      thing.x -= SPAN * lane.direction
    end
  end
end

-- Finds the car, train or log at a place. The reach makes it a bit wider or smaller.
function lanes.find(lane, x, reach)
  for _, thing in lane.things do
    if not thing.is_floor and math.abs(thing.x - x) < thing.half + reach then
      return thing
    end
  end

  return nil
end

return lanes
