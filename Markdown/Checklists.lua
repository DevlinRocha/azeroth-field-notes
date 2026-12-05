local _, ns = ...

local Checklists = {}
ns.Checklists = Checklists

-- Each outer task list owns its nested tasks. Lists without direct tasks can
-- contain several separate checklists.
function Checklists.Index(document, noteTitle)
    local groups, byAnchor, titles = {}, {}, {}

    local function Walk(nodes, heading, parentGroup)
        for _, node in ipairs(nodes) do
            if node.kind == "heading" then
                local text = ns.Inline.Plain(node.runs, true)
                heading = text ~= "" and text or heading
            elseif node.kind == "list" then
                local group = parentGroup
                if not group then
                    for _, item in ipairs(node.children) do
                        if item.taskOffset then
                            local title = heading or noteTitle
                            local count = (titles[title] or 0) + 1
                            titles[title] = count
                            group = {
                                title = count > 1 and (title .. " · " .. count) or title, tasks = {}, anchors = {},
                            }
                            groups[#groups + 1] = group
                            node.checklist = group
                            break
                        end
                    end
                end
                for _, item in ipairs(node.children) do
                    if item.taskOffset then
                        local anchor = item.taskOffset - 1
                        local label = ns.Inline.Plain(item.children[1].runs, true):gsub("%s+", " ")
                        group.tasks[#group.tasks + 1] = {
                            text = label ~= "" and label or "Untitled task", checked = item.checked, offset = item.taskOffset,
                        }
                        group.anchors[#group.anchors + 1] = anchor
                        byAnchor[anchor] = group
                    end
                    Walk(item.children, heading, group)
                end
            elseif node.children then
                Walk(node.children, heading, parentGroup)
            end
        end
    end

    Walk(document)
    return groups, byAnchor
end
