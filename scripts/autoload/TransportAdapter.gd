class_name TransportAdapter
extends RefCounted
## 联机传输层抽象（M2-5B / M2-6A）
##
## 目的：把「用什么网络后端建房 / 加房」从 NetworkManager 里抽出来，
## 让 ENet 直连与 Steam 好友直连共用同一套上层调用。
## - ENet：Godot 原生 ENetMultiplayerPeer，局域网与公网 UDP 直连（默认方案，行为与旧版 100% 一致）
## - Steam：GodotSteam 的 SteamMultiplayerPeer，走 Steam Datagram Relay（SDR）中继，
##   双方都无需公网 IP；Steam 未就绪 / 未装插件时 is_available() 恒为 false，自动回退 ENet。
##
## 统一接口（子类必须实现）：
##   create_server(port, max_clients) -> MultiplayerPeer  失败返回 null，错误码见 last_error
##   create_client(address, port) -> MultiplayerPeer      失败返回 null，错误码见 last_error
##   get_transport_name() -> String
##   is_available() -> bool

## 最近一次 create_server / create_client 的错误码（OK 表示成功）
var last_error: Error = OK


## 传输协议显示名（大厅状态条直接展示）
func get_transport_name() -> String:
	return "ENet"


## 当前运行环境是否真的能用这套传输（Steam 未装插件时为 false）
func is_available() -> bool:
	return true


## 创建服务端 MultiplayerPeer；子类实现
func create_server(_port: int, _max_clients: int) -> MultiplayerPeer:
	last_error = ERR_UNAVAILABLE
	return null


## 创建客户端 MultiplayerPeer；子类实现
func create_client(_address: String, _port: int) -> MultiplayerPeer:
	last_error = ERR_UNAVAILABLE
	return null


## 工厂方法：联机层唯一需要认识「具体传输实现」的地方。
## 默认仍然返回 ENet，保证专用服 / 靶场 / 局域网老流程 100% 原样；
## 需要 Steam 时由 NetworkManager 显式调用 create_steam()。
static func create_default() -> TransportAdapter:
	return ENetTransport.new()


## 按当前运行环境挑选可用的 Steam 传输；Steam 不可用时返回 null（调用方据此回退 ENet）
static func create_steam() -> TransportAdapter:
	var steam := SteamTransport.new()
	return steam if steam.is_available() else null


## 取 SteamManager 自动加载节点（不写死路径常量，避免 headless/单元测试环境下解析失败）
static func get_steam_manager() -> Node:
	var loop := Engine.get_main_loop()
	var tree := loop as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("SteamManager")


## ENet 传输：Godot 原生 ENetMultiplayerPeer，局域网与公网 UDP 直连（当前线上方案）
class ENetTransport extends TransportAdapter:
	func get_transport_name() -> String:
		return "ENet"


	func is_available() -> bool:
		return true


	func create_server(port: int, max_clients: int) -> MultiplayerPeer:
		var peer := ENetMultiplayerPeer.new()
		last_error = peer.create_server(port, max_clients)
		return peer if last_error == OK else null


	func create_client(address: String, port: int) -> MultiplayerPeer:
		var peer := ENetMultiplayerPeer.new()
		last_error = peer.create_client(address, port)
		return peer if last_error == OK else null


## Steam 传输：Steam Datagram Relay 好友直连（P2P + 中继，无需公网 IP）
## 依赖 addons/godotsteam 提供的 SteamMultiplayerPeer（MultiplayerPeerExtension 子类）。
## 实测签名（GodotSteam 4.24，2026-12 用 ClassDB.class_get_method_list 实测，严禁凭记忆改写）：
##   create_host(virtual_port: int) -> int
##   create_client(steam_id: int, virtual_port: int) -> int
##   host_with_lobby(lobby_id: int) -> int      ← 以大厅为锚点建主（推荐：同机多开不撞 virtual_port）
##   connect_to_lobby(lobby_id: int) -> int     ← 以大厅为锚点连房主（推荐）
##   create_lobby(...) 不存在；大厅创建走 Steam 单例的 createLobby(...)
class SteamTransport extends TransportAdapter:
	## Steam 虚拟端口：同一条 SteamID 连接上的逻辑端口号，双方必须一致
	const VIRTUAL_PORT: int = 27015
	## Steam 大厅成员上限即真实连接上限，这里不再二次限制
	const PEER_CLASS: String = "SteamMultiplayerPeer"


	func get_transport_name() -> String:
		return "SteamSDR"


	## 只有「SteamManager 已就绪」且「插件确实注册了 SteamMultiplayerPeer」才可用
	func is_available() -> bool:
		var manager := get_steam_manager()
		if manager == null or not manager.has_method("is_steam_ready"):
			return false
		if not bool(manager.call("is_steam_ready")):
			return false
		return ClassDB.class_exists(PEER_CLASS)


	func create_server(port: int, _max_clients: int) -> MultiplayerPeer:
		last_error = ERR_UNAVAILABLE
		if not is_available():
			return null

		var peer := _instantiate_peer()
		if peer == null:
			return null

		var virtual_port := port if port > 0 else VIRTUAL_PORT
		# 不同版本 SteamMultiplayerPeer 的方法名/签名可能漂移（create_host vs create_lobby），
		# 先探测再调用：签名不符时只置 last_error 并返回 null，让调用方回退 ENet，绝不抛引擎错误
		if not peer.has_method("create_host"):
			push_warning("[SteamTransport] SteamMultiplayerPeer 缺少 create_host(virtual_port)，本版本不支持 Steam 直连，回退 ENet")
			return null
		var code: int = int(peer.call("create_host", virtual_port))
		@warning_ignore("int_as_enum_without_cast")
		last_error = code
		if last_error != OK:
			return null
		return peer as MultiplayerPeer


	## 以 Steam Lobby 为锚点建主（推荐路径）：连接天然绑定大厅，同机多开也不会撞 virtual_port
	## 老版本插件没有 host_with_lobby 时自动退回 create_host(virtual_port)
	func create_host_for_lobby(lobby_id: int) -> MultiplayerPeer:
		if lobby_id <= 0:
			return create_server(0, 0)
		last_error = ERR_UNAVAILABLE
		if not is_available():
			return null
		var peer := _instantiate_peer()
		if peer == null:
			return null
		if not peer.has_method("host_with_lobby"):
			push_warning("[SteamTransport] 本版本无 host_with_lobby，改用 create_host(virtual_port)")
			last_error = ERR_UNAVAILABLE
			return create_server(0, 0)
		var code: int = int(peer.call("host_with_lobby", lobby_id))
		@warning_ignore("int_as_enum_without_cast")
		last_error = code
		if last_error != OK:
			return null
		return peer as MultiplayerPeer


	## 以 Steam Lobby 为锚点连房主（推荐路径）：老版本退回 create_client(steam_id, virtual_port)
	func create_client_for_lobby(lobby_id: int) -> MultiplayerPeer:
		if lobby_id <= 0:
			last_error = ERR_INVALID_PARAMETER
			return null
		last_error = ERR_UNAVAILABLE
		if not is_available():
			return null
		var peer := _instantiate_peer()
		if peer == null:
			return null
		if not peer.has_method("connect_to_lobby"):
			push_warning("[SteamTransport] 本版本无 connect_to_lobby，改用 create_client(steam_id, virtual_port)")
			last_error = ERR_UNAVAILABLE
			return null
		var code: int = int(peer.call("connect_to_lobby", lobby_id))
		@warning_ignore("int_as_enum_without_cast")
		last_error = code
		if last_error != OK:
			return null
		return peer as MultiplayerPeer


	## address 传入房主的 SteamID64 字符串（Steam 传输没有 IP 概念）
	func create_client(address: String, port: int) -> MultiplayerPeer:
		last_error = ERR_UNAVAILABLE
		if not is_available():
			return null

		var host_steam_id := _parse_steam_id(address)
		if host_steam_id == 0:
			last_error = ERR_INVALID_PARAMETER
			return null

		var peer := _instantiate_peer()
		if peer == null:
			return null

		var virtual_port := port if port > 0 else VIRTUAL_PORT
		if not peer.has_method("create_client"):
			push_warning("[SteamTransport] SteamMultiplayerPeer 缺少 create_client(steam_id, virtual_port)，本版本不支持 Steam 直连，回退 ENet")
			return null
		var code: int = int(peer.call("create_client", host_steam_id, virtual_port))
		@warning_ignore("int_as_enum_without_cast")
		last_error = code
		if last_error != OK:
			return null
		return peer as MultiplayerPeer


	## 打开 SDR 中继（房主必须开，否则双方 NAT 不通时无法建立连接）
	func _instantiate_peer() -> Object:
		if not ClassDB.class_exists(PEER_CLASS):
			last_error = ERR_UNAVAILABLE
			return null
		var peer: Object = ClassDB.instantiate(PEER_CLASS)
		if peer == null:
			last_error = ERR_CANT_CREATE
			return null
		if peer is MultiplayerPeer:
			# 属性由 GDExtension 暴露，用 set() 写，避免静态类型检查依赖插件
			peer.set("server_relay", true)
			peer.set("no_delay", true)
		return peer


	static func _parse_steam_id(address: String) -> int:
		var text := address.strip_edges()
		if text.is_empty():
			return 0
		if not text.is_valid_int():
			return 0
		return text.to_int()

