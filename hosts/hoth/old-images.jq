group_by(.repository)[]
| select(.[0].repository == "ghcr.io/danibram/konae"
      or .[0].repository == "ghcr.io/danibram/immich-proxy-go")
| (map(select(.Containers > 0) | .Created) | min) as $active
| select($active != null)
| unique_by(.Id)
| map(select(.Containers == 0 and (.Created | type) == "number" and .Created < $active))
| sort_by(.Created) | reverse
| .[1:][]
| select(.tag == "<none>" and .Created < now - 7 * 86400)
| .Id | select(test("^[0-9a-f]{64}$"))
