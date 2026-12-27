--!strict
-- The E key. Movement signatures (swing, fly) run on the client, which owns its
-- character's physics; the rest cast one technique, named here. The server
-- only accepts an E cast that matches this table, which the exporter fills in.

local RulesData = require("./Data/Rules")

return RulesData.SIGNATURE :: { [string]: string }
