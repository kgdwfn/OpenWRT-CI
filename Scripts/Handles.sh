#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

FEEDS_PATH="./feeds"
PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || [ -f "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#关闭GnuTLS的TPM2自动探测，避免引入未声明的TSS2依赖
GNUTLS_FILE="$FEEDS_PATH/packages/libs/gnutls/Makefile"
FIX "gnutls" "$GNUTLS_FILE" sed -i '/package.mk/a CONFIGURE_ARGS += --without-tpm2' "$GNUTLS_FILE"

#修改argon主题字体和颜色
ARGON_FILE="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$ARGON_FILE" sed -i "s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" "$ARGON_FILE"

#修改aurora菜单式样
AURORA_PATH="$PACKAGE_PATH/luci-app-aurora-config/root/usr/share/aurora"
FIX "theme-aurora" "$AURORA_PATH" find "$AURORA_PATH" -type f -name '*.template' -exec sed -i \
	"s/nav_type '.*'/nav_type 'dropdown'/g; s/struct_radius_base '.*'/struct_radius_base '0.125rem'/g" {} +

#修改natmapt菜单位置
NATMAPT_FILE="$PACKAGE_PATH/luci-app-natmapt/root/usr/share/luci/menu.d/luci-app-natmap.json"
FIX "natmapt" "$NATMAPT_FILE" sed -i "s/network/services/g" "$NATMAPT_FILE"

# ===== PassWall 出厂 DNS 默认值修正 =====
# 上游 0_default_config 默认 dns_mode='tcp' + remote_dns='1.1.1.1'，
# 可信 DNS 走明文 TCP 53 直连 1.1.1.1，在国内网络不可达：
# chinadns-ng 拿不到可信应答 -> 域名解析不出来 -> 主界面四项检测与客户端出海全部失败。
# 节点检测（test.sh）走 socks5h 直连节点，不经过这条 DNS 链路，所以会误报"通"。
# 这里把出厂默认改为 sing-box + 域名形式 DoH（现网实测可用）。
PW_DEFAULT="$PACKAGE_PATH/luci-app-passwall/root/usr/share/passwall/0_default_config"
FIX "passwall-default-dns" "$PW_DEFAULT" sed -i \
	"s|^\toption dns_mode 'tcp'|\toption dns_mode 'sing-box'\n\toption v2ray_dns_mode 'doh'\n\toption remote_dns_doh 'https://cloudflare-dns.com/dns-query'|" \
	"$PW_DEFAULT"

# 把域名形式 DoH 补进 LuCI 候选列表，并显式设为该字段的默认值，
# 避免在 Web 界面点保存时回落到 IP 形式 DoH（https://1.1.1.1/dns-query 实测不通）。
PW_GLOBAL="$PACKAGE_PATH/luci-app-passwall/luasrc/model/cbi/passwall/client/global.lua"
FIX "passwall-doh-option" "$PW_GLOBAL" sed -i \
	-e 's|^o.default = o.keylist\[1\]|o.default = "https://cloudflare-dns.com/dns-query"|' \
	-e '/^o:value("https:\/\/1.1.1.1\/dns-query", "1.1.1.1 (CloudFlare)")/i o:value("https://cloudflare-dns.com/dns-query", "cloudflare-dns.com (CloudFlare)")' \
	"$PW_GLOBAL"

# ===== 升级/恢复旧配置时的兜底 =====
# 上游 uci-defaults 仅在 /etc/config/passwall 不存在或为空时才拷贝默认配置，
# 从备份还原（sysupgrade 保留配置）会留下旧的 dns_mode='tcp'，上面的补丁对它无效。
# 因此在 rootfs 里放一个独立 uci-defaults；只在精确命中"出厂危险默认"时才纠正，
# 用户自定义过的 DNS 配置一律不动。
PW_UCI_DIR="./files/etc/uci-defaults"
mkdir -p "$PW_UCI_DIR"
cat > "$PW_UCI_DIR/zz-passwall-dns" <<'EOF'
#!/bin/sh
# 纠正 PassWall 出厂默认的可信 DNS（明文 TCP 1.1.1.1 在国内不可达）
[ -x /usr/bin/sing-box ] || exit 0
[ -f /etc/config/passwall ] || exit 0

_shunt=$(uci -q get passwall.@global[0].dns_shunt)
[ "$_shunt" = "smartdns" ] && exit 0

_mode=$(uci -q get passwall.@global[0].dns_mode)
_remote=$(uci -q get passwall.@global[0].remote_dns)
_proto=$(uci -q get passwall.@global[0].v2ray_dns_mode)

if [ "$_mode" = "tcp" ] && { [ -z "$_remote" ] || [ "$_remote" = "1.1.1.1" ]; } && [ "$_proto" != "doh" ]; then
	uci -q batch <<-UCI
		set passwall.@global[0].dns_mode='sing-box'
		set passwall.@global[0].v2ray_dns_mode='doh'
		set passwall.@global[0].remote_dns_doh='https://cloudflare-dns.com/dns-query'
		commit passwall
	UCI
	logger -t passwall-dns "default remote DNS tcp://1.1.1.1 corrected to sing-box DoH"
fi
exit 0
EOF
chmod +x "$PW_UCI_DIR/zz-passwall-dns"
echo "passwall rootfs uci-defaults has been installed!"
