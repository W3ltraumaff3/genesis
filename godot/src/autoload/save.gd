extends Node
## Save: world saves under user://worlds/, versioned with migrations. Owner: stream SIM.
## `persist` is false in tests so nothing touches the user folder.

var persist := true
