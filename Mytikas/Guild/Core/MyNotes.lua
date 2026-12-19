-- The player's own notes on guild members, pure. They live only in this account's GuildyDB and never go
-- to anyone: no other Guildy user, no guild note, no chat. One note per character, kept across guilds
-- (a member who leaves and comes back finds the note again):
--   GuildyDB.myNotes = { [nameKey] = "text" }
local _, ns = ...

local MyNotes = {}
ns.MyNotes = MyNotes

MyNotes.MAX = 255 -- letters (the edit box's limit, as long as a guild note can be twice over)

-- The text as it is kept: one line, no spaces at the ends, at most MAX letters; nil when nothing is left
function MyNotes.Clean(text)
  if type(text) ~= "string" then return nil end
  -- (a "|" typed into an edit box comes out escaped as "||", so the note shows as it was typed)
  text = text:gsub("[\r\n\t]+", " "):match("^%s*(.-)%s*$")
  if text == "" then return nil end
  if #text > MyNotes.MAX then
    -- Private notes use SetMaxLetters. Find the start of the first extra
    -- UTF-8 character by skipping continuation bytes (Lua 5.1 counts bytes).
    local letters = 0
    for pos in text:gmatch("()[^\128-\191]") do
      if letters == MyNotes.MAX then
        text = text:sub(1, pos - 1)
        -- Keep escaped pipes whole when the cutoff falls between the bars.
        if #text:match("|*$") % 2 == 1 then text = text:sub(1, -2) end
        text = text:match("^(.-)%s*$")
        break
      end
      letters = letters + 1
    end
  end
  return text ~= "" and text or nil
end

-- The note on the member with this key (Names.Key), nil when there is none
function MyNotes.Get(db, key)
  local notes = type(db) == "table" and db.myNotes
  local text = type(notes) == "table" and key and notes[key]
  return type(text) == "string" and text ~= "" and text or nil
end

-- Keeps text as the note on key (an empty text removes it). Returns the note as it is kept now.
function MyNotes.Set(db, key, text)
  if type(db) ~= "table" or type(key) ~= "string" or key == "" then return nil end
  text = MyNotes.Clean(text)
  if type(db.myNotes) ~= "table" then db.myNotes = {} end
  db.myNotes[key] = text
  return text
end
