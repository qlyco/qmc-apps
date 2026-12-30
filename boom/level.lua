-- Builds and draws the level of a theme from its map.
-- In every map, # is a wall and @ is where the player starts. A theme gives the other letters a meaning.
local WIDTH = 320
local HORIZON = 120
local FOCAL_LENGTH = 200

local CELL = 3
local TILE_PIXELS = 64
local WALL_PIXELS = 128
local WALL = "#"
local START = "@"
local CELLS_PER_BANNER = 4

local FAR = 45
local FOG_FAR = 26
local BEHIND = -4
local FOG_START = 9
local FOG_END = 22
local FOG_STEPS = 8
local FOG_TOP = 3.4
local FOG_BOTTOM = 1.7
local TRANSPARENT = 32

-- https://en.wikipedia.org/wiki/Ordered_dithering
local BAYER_MATRIX = {
  { 0, 8, 2, 10 },
  { 12, 4, 14, 6 },
  { 3, 11, 1, 9 },
  { 15, 7, 13, 5 },
}

local FLAT = math.pi / 2
local SKY_SCALE = 4 / 3
local LOOK_STEP = 0.5
local FAR_AWAY = 1000

local SIDES = {
  { column = 0, row = 1, angle = 0 },
  { column = -1, row = 0, angle = math.pi / 2 },
  { column = 0, row = -1, angle = math.pi },
  { column = 1, row = 0, angle = -math.pi / 2 },
}

local level = { obstacles = {}, spawns = {}, start = { x = 0, z = 0 }, sight = 0 }

local theme
local columns, rows = 0, 0
local meshes = {}
local things = {}
local walls = {}
local fog = {}
local steps = {}
local player_column, player_row
local tiles, wall_tiles, sky, floor, ceiling

local function read_cell(column, row)
  local line = theme.map[row] or ""
  local cell = line:sub(column, column)

  return cell == "" and WALL or cell
end

local function cell_center(column, row)
  return (column - (columns + 1) / 2) * CELL, ((rows + 1) / 2 - row) * CELL
end

local function find_cell(x, z)
  return math.round(x / CELL + (columns + 1) / 2), math.round((rows + 1) / 2 - z / CELL)
end

local function add_thing(thing, x, z)
  local model = thing.models[math.random(#thing.models)]
  local added = { x = x + (thing.x or 0), z = z + (thing.z or 0), radius = thing.radius, is_tall = thing.is_tall }

  if not meshes[model] then
    meshes[model] = loadmesh(level.folder .. "/models/" .. model .. ".obj")
  end

  added.mesh = meshes[model]
  table.insert(things, added)

  if thing.radius then
    table.insert(level.obstacles, added)
  end
end

local function add_walls(column, row)
  for i, side in SIDES do
    if read_cell(column + side.column, row + side.row) ~= WALL then
      local x, z = cell_center(column + side.column / 2, row + side.row / 2)
      local has_banner = (column + row) % CELLS_PER_BANNER == 0
      local number = has_banner and theme.wall.banner or theme.wall.number

      -- Walls to the sides use the next tile, which is darker.
      table.insert(walls, { x = x, z = z, angle = side.angle, number = number, shade = (i + 1) % 2 })
    end
  end
end

local function read_map()
  for row = 1, rows do
    for column = 1, columns do
      local cell = read_cell(column, row)
      local x, z = cell_center(column, row)

      if cell == WALL then
        add_walls(column, row)
      elseif cell == START then
        level.start = { x = x, z = z }
      end

      for _, thing in theme.things[cell] or {} do
        add_thing(thing, x, z)
      end

      if cell == theme.spawn then
        table.insert(level.spawns, { x = x, z = z })
      end
    end
  end
end

-- Puts the tiles of all cells into one large sprite.
local function create_ground(find_tile)
  local width = columns * TILE_PIXELS
  local pixels = buffer.create(width * rows * TILE_PIXELS)
  local source = buffer.fromstring(tiles.pixels)

  for row = 1, rows do
    for column = 1, columns do
      local first = find_tile(read_cell(column, row)) * TILE_PIXELS * TILE_PIXELS

      for line = 0, TILE_PIXELS - 1 do
        local target = ((row - 1) * TILE_PIXELS + line) * width + (column - 1) * TILE_PIXELS
        buffer.copy(pixels, target, source, first + line * TILE_PIXELS, TILE_PIXELS)
      end
    end
  end

  return { width = width, height = rows * TILE_PIXELS, pixels = buffer.tostring(pixels) }
end

-- Every step covers more pixels than the one before it.
local function create_fog()
  for step = 1, FOG_STEPS do
    local distance = FOG_START + (FOG_END - FOG_START) * (step - 1) / (FOG_STEPS - 1)
    local top = math.max(0, HORIZON - FOG_TOP * FOCAL_LENGTH // distance) // 4 * 4
    local height = (HORIZON + FOG_BOTTOM * FOCAL_LENGTH // distance - top) // 4 * 4
    local lines = ""

    for _, matrix_row in BAYER_MATRIX do
      local pixels = ""

      for _, value in matrix_row do
        pixels = pixels .. string.char(value < step * 16 / FOG_STEPS and theme.horizon_color or TRANSPARENT)
      end

      lines = lines .. pixels:rep(WIDTH / 4)
    end

    fog[step] = { distance = distance, top = top, width = WIDTH, height = height, pixels = lines:rep(height / 4) }
  end
end

local function load_sprites(name, size)
  return loadspr(level.folder .. "/pictures/" .. name .. ".png", size, size)
end

function level.load(folder, new_theme)
  theme = new_theme
  columns, rows = #theme.map[1], #theme.map
  meshes, things, walls, fog = {}, {}, {}, {}
  player_column, player_row = nil, nil
  level.folder, level.obstacles, level.spawns = folder, {}, {}
  level.sight = theme.has_fog and FOG_END or FAR

  tiles = load_sprites(theme.tiles, TILE_PIXELS)
  wall_tiles = theme.wall.tiles and load_sprites(theme.wall.tiles, WALL_PIXELS)
  sky = theme.sky and load_sprites(theme.sky)

  if theme.wall.model then
    meshes.wall = loadmesh(folder .. "/models/" .. theme.wall.model .. ".obj")
  end

  floor = create_ground(function(cell)
    return theme.floors and theme.floors[cell] or theme.floor
  end)

  ceiling = theme.ceiling and create_ground(function()
    return theme.ceiling
  end)

  if theme.has_fog then
    create_fog()
  end

  read_map()
end

local function is_wall(x, z)
  return read_cell(find_cell(x, z)) == WALL
end

local function push_out_of_walls(x, z, radius)
  local column, row = find_cell(x, z)

  for near_row = row - 1, row + 1 do
    for near_column = column - 1, column + 1 do
      if read_cell(near_column, near_row) == WALL then
        local wall_x, wall_z = cell_center(near_column, near_row)
        local close_x = math.clamp(x, wall_x - CELL / 2, wall_x + CELL / 2)
        local close_z = math.clamp(z, wall_z - CELL / 2, wall_z + CELL / 2)
        local distance = math.sqrt((x - close_x) ^ 2 + (z - close_z) ^ 2)

        if distance < radius and distance > 0 then
          x = close_x + (x - close_x) / distance * radius
          z = close_z + (z - close_z) / distance * radius
        end
      end
    end
  end

  return x, z
end

-- Moves something round out of the things and walls.
function level.push_out(x, z, radius)
  for _, thing in level.obstacles do
    local away_x, away_z = x - thing.x, z - thing.z
    local distance = math.sqrt(away_x * away_x + away_z * away_z)
    local closest = thing.radius + radius

    if distance < closest and distance > 0 then
      x = thing.x + away_x / distance * closest
      z = thing.z + away_z / distance * closest
    end
  end

  return push_out_of_walls(x, z, radius)
end

-- Returns the distance to the closest wall or tall thing on a line.
function level.find_cover(x, z, forward_x, forward_z)
  local closest = level.sight

  for _, thing in level.obstacles do
    local to_x, to_z = thing.x - x, thing.z - z
    local ahead = to_x * forward_x + to_z * forward_z
    local beside = math.abs(to_x * forward_z - to_z * forward_x)

    if thing.is_tall and ahead > 0 and ahead < closest and beside < thing.radius then
      closest = ahead
    end
  end

  for distance = 0, closest, LOOK_STEP do
    if is_wall(x + forward_x * distance, z + forward_z * distance) then
      return distance
    end
  end

  return closest
end

local function is_blocked(column, row)
  local cell = read_cell(column, row)

  for _, thing in theme.things[cell] or {} do
    if thing.radius then
      return true
    end
  end

  return cell == WALL
end

local function is_free_between(x, z, other_x, other_z, is_free)
  local to_x, to_z = other_x - x, other_z - z
  local distance = math.sqrt(to_x * to_x + to_z * to_z)

  for step = LOOK_STEP, distance, LOOK_STEP do
    if not is_free(find_cell(x + to_x * step / distance, z + to_z * step / distance)) then
      return false
    end
  end

  return true
end

function level.can_see(x, z, other_x, other_z)
  return is_free_between(x, z, other_x, other_z, function(column, row)
    return read_cell(column, row) ~= WALL
  end)
end

function level.can_walk(x, z, other_x, other_z)
  local first_column, first_row = find_cell(x, z)
  local last_column, last_row = find_cell(other_x, other_z)

  return is_free_between(x, z, other_x, other_z, function(column, row)
    local is_first = column == first_column and row == first_row
    local is_last = column == last_column and row == last_row

    return is_first or is_last or not is_blocked(column, row)
  end)
end

-- Counts how many cells every cell is away from the player.
-- https://en.wikipedia.org/wiki/Breadth-first_search#Pseudocode
function level.find_ways(x, z)
  local column, row = find_cell(x, z)

  if column == player_column and row == player_row then
    return
  end

  player_column, player_row = column, row
  steps = {}
  steps[row * columns + column] = 0

  local queue = { { column = column, row = row } }

  for _, cell in queue do
    for _, side in SIDES do
      local next_column, next_row = cell.column + side.column, cell.row + side.row
      local number = next_row * columns + next_column

      if not steps[number] and not is_blocked(next_column, next_row) then
        steps[number] = steps[cell.row * columns + cell.column] + 1
        table.insert(queue, { column = next_column, row = next_row })
      end
    end
  end
end

-- Returns the center of the next cell on the way to the player.
function level.next_cell_center(x, z)
  local column, row = find_cell(x, z)
  local best_column, best_row, fewest = column, row, FAR_AWAY

  for _, side in SIDES do
    local count = steps[(row + side.row) * columns + column + side.column] or FAR_AWAY

    if count < fewest then
      best_column, best_row, fewest = column + side.column, row + side.row, count
    end
  end

  return cell_center(best_column, best_row)
end

local function draw_sky(angle)
  local width = sky.width * SKY_SCALE
  local x = (WIDTH / 2 - angle * FOCAL_LENGTH) % width

  drawspr(sky, 0, x, 0, 0, SKY_SCALE)
  drawspr(sky, 0, x - width, 0, 0, SKY_SCALE)
end

local function draw_wall(wall)
  if not wall_tiles then
    drawmesh(meshes.wall, wall.x, 0, wall.z, 0, wall.angle)
    return
  end

  projectspr(wall_tiles, wall.number + wall.shade, wall.x, CELL / 2, wall.z, 0, wall.angle, 0, CELL)

  if theme.wall.upper then
    projectspr(wall_tiles, theme.wall.upper + wall.shade, wall.x, CELL * 1.5, wall.z, 0, wall.angle, 0, CELL)
  end
end

function level.draw(x, z, angle)
  local forward_x, forward_z = math.sin(angle), math.cos(angle)
  local far = theme.has_fog and FOG_FAR or FAR

  local function is_ahead(thing)
    local ahead = (thing.x - x) * forward_x + (thing.z - z) * forward_z
    return ahead > BEHIND and ahead < far
  end

  clear(theme.horizon_color)

  if sky then
    draw_sky(angle)
  end

  projectspr(floor, 0, 0, 0, 0, FLAT, 0, 0, columns * CELL)

  if ceiling then
    projectspr(ceiling, 0, 0, CELL, 0, FLAT, 0, 0, columns * CELL)
  end

  for _, wall in walls do
    if is_ahead(wall) then
      draw_wall(wall)
    end
  end

  for _, thing in things do
    if is_ahead(thing) then
      drawmesh(thing.mesh, thing.x, 0, thing.z)
    end
  end
end

function level.draw_fog()
  for _, layer in fog do
    depth(layer.distance)
    drawspr(layer, 0, 0, layer.top)
  end

  depth()
end

return level
