-- Everything is seen from the same angle, so most models are drawn only once and kept as a picture.
local obj = include("libobj")

local SCREEN_WIDTH = 640
local SCREEN_HEIGHT = 360
local TILE = 44
local YAW = math.rad(20)
local PITCH = math.rad(48)
local COS_YAW, SIN_YAW = math.cos(YAW), math.sin(YAW)
local COS_PITCH, SIN_PITCH = math.cos(PITCH), math.sin(PITCH)

local LIGHT = { right = -0.45, up = 0.8, away = -0.4 }
local NORMAL_LIGHT = 3
local LIGHT_STRENGTH = 1.9
local SHADOW_RIGHT = 0.45
local SHADOW_AWAY = 0.25
local TRANSPARENT = 32
local COLOR_COUNT = 32

local models = {}

-- Turns a place in the world into a place on the screen, both seen from the middle.
function models.project(x, up, z)
  local depth = z * COS_YAW - x * SIN_YAW
  return (x * COS_YAW + z * SIN_YAW) * TILE, -(up * COS_PITCH + depth * SIN_PITCH) * TILE
end

local function find_direction(a, b, c)
  local x1, y1, z1 = b.x - a.x, b.y - a.y, b.z - a.z
  local x2, y2, z2 = c.x - a.x, c.y - a.y, c.z - a.z
  local x, y, z = y1 * z2 - z1 * y2, z1 * x2 - x1 * z2, x1 * y2 - y1 * x2
  local length = math.max(math.sqrt(x * x + y * y + z * z), 1e-9)

  return { x = x / length, y = y / length, z = z / length }
end

function models.load(path, width, height, depth)
  local points, triangles = obj.load(path)

  for _, point in points do
    point.x *= width
    point.y *= height or width
    point.z *= depth or width
  end

  for _, triangle in triangles do
    triangle.direction = find_direction(triangle.a, triangle.b, triangle.c)
  end

  return { points = points, triangles = triangles }
end

-- The models look at the camera. The angle turns them to the right.
local function turn(model, angle, size, squash)
  local cos, sin = math.cos(angle), math.sin(angle)

  for _, point in model.points do
    local right, away = point.x * cos + point.z * sin, point.x * sin - point.z * cos
    local up = point.y * squash
    local depth = away * COS_YAW - right * SIN_YAW

    point.right, point.away, point.up = right, away, up
    point.depth = depth * COS_PITCH - up * SIN_PITCH
    point.screen_x = (right * COS_YAW + away * SIN_YAW) * TILE * size
    point.screen_y = -(up * COS_PITCH + depth * SIN_PITCH) * TILE * size
  end

  for _, triangle in model.triangles do
    local direction = triangle.direction
    local right, away = direction.x * cos + direction.z * sin, direction.x * sin - direction.z * cos
    local light = right * LIGHT.right + direction.y * LIGHT.up + away * LIGHT.away

    triangle.color = triangle.material[math.round(NORMAL_LIGHT + light * LIGHT_STRENGTH)]
    triangle.depth = triangle.a.depth + triangle.b.depth + triangle.c.depth
  end

  table.sort(model.triangles, function(first, second) return first.depth > second.depth end)
end

local function draw_triangles(model, x, y)
  for _, triangle in model.triangles do
    local a, b, c = triangle.a, triangle.b, triangle.c
    local is_front = (b.screen_x - a.screen_x) * (c.screen_y - a.screen_y)
      < (c.screen_x - a.screen_x) * (b.screen_y - a.screen_y)

    if is_front then
      filltriangle(
        x + a.screen_x, y + a.screen_y, x + b.screen_x, y + b.screen_y, x + c.screen_x, y + c.screen_y, triangle.color
      )
    end
  end
end

local function draw_shadow(model, x, y, shadow_color)
  for _, point in model.points do
    point.shadow_x, point.shadow_y =
      models.project(point.right + point.up * SHADOW_RIGHT, 0, point.away + point.up * SHADOW_AWAY)
  end

  for _, triangle in model.triangles do
    local a, b, c = triangle.a, triangle.b, triangle.c

    filltriangle(
      x + a.shadow_x, y + a.shadow_y, x + b.shadow_x, y + b.shadow_y, x + c.shadow_x, y + c.shadow_y, shadow_color
    )
  end
end

function models.draw(model, x, y, angle, size, squash, shadow_color)
  turn(model, angle, size, squash)

  if shadow_color then
    draw_shadow(model, x, y, shadow_color)
  end

  draw_triangles(model, x, y)
end

local function find_unused_color(model, shadow_color)
  local is_used = { [shadow_color or 0] = true }

  for _, triangle in model.triangles do
    is_used[triangle.color] = true
  end

  for number = 0, COLOR_COUNT - 1 do
    if not is_used[number] then
      return number
    end
  end

  return 0
end

function models.make_picture(model, angle, shadow_color)
  local middle_x, middle_y = SCREEN_WIDTH // 2, SCREEN_HEIGHT // 2
  local left, top, right, bottom = 0, 0, 0, 0

  turn(model, angle, 1, 1)

  local background = find_unused_color(model, shadow_color)

  clear(background)

  if shadow_color then
    draw_shadow(model, middle_x, middle_y, shadow_color)
  end

  draw_triangles(model, middle_x, middle_y)

  for _, point in model.points do
    left = math.min(left, point.screen_x, point.shadow_x or 0)
    right = math.max(right, point.screen_x, point.shadow_x or 0)
    top = math.min(top, point.screen_y, point.shadow_y or 0)
    bottom = math.max(bottom, point.screen_y, point.shadow_y or 0)
  end

  left, top = left // 1 - 1, top // 1 - 1

  local width, height = right // 1 - left + 2, bottom // 1 - top + 2
  local pixels = buffer.create(width * height)

  for row = 0, height - 1 do
    for column = 0, width - 1 do
      local pixel_color = getpixel(middle_x + left + column, middle_y + top + row)
      buffer.writeu8(pixels, row * width + column, pixel_color == background and TRANSPARENT or pixel_color)
    end
  end

  return { width = width, height = height, pixels = buffer.tostring(pixels), left = left, top = top }
end

function models.draw_picture(picture, x, y)
  drawspr(picture, 0, x + picture.left, y + picture.top)
end

return models
