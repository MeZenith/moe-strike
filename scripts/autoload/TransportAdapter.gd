class_name TransportAdapter
extends RefCounted
## 联机传输层抽象（M2-5B）
##
## 目的：把「用什么网络后端建房 / 加房」从 NetworkManager 里抽出来，
## 让 ENet 直连与未来的 Steam 好友直连共用同一套上层调用。
## - 当前启用 ENet（封装 Godot 原生 ENetMultiplayerPeer，行为与旧版 100% 一致）
## - 预留 SteamTransport（GodotSteam + Steam Datagram Relay 好友直连）占位，
##   接入插件后只需替换 TransportAdapter.create_default() 的返回值，NetworkManager 无需改动。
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
## 将来接入 GodotSteam：把这里改成
##   return SteamTransport.new() if SteamTransport.new().is_available() else ENetTransport.new()
## 其余建房 / 加房逻辑原样复用。
static func create_default() -> TransportAdapter:
	return ENetTransport.new()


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


## Steam 传输占位：Steam Datagram Relay 好友直连（P2P，无需公网 IP）
## 未安装 GodotSteam 插件时 is_available() 恒为 false，大厅据此显示「即将上线」
class SteamTransport extends TransportAdapter:
	func get_transport_name() -> String:
		return "SteamSDR"


	func is_available() -> bool:
		return false


	func create_server(_port: int, _max_clients: int) -> MultiplayerPeer:
		last_error = ERR_UNAVAILABLE
		return null


	func create_client(_address: String, _port: int) -> MultiplayerPeer:
		last_error = ERR_UNAVAILABLE
		return null
