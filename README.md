# Краткое описание
  - install-kpbr.sh - настраивает маршрутизацию по доменным именам.
  - test-kpbr.sh - диагностическая проверка по настройке kpbr
  - update-kpbr.sh - обновляет списки nftset.conf, vpn-cidrs.lst и wan-cidrs.lst на актуальные из репы.
  - uninstall-kpbr.sh - удаляет kpbr.
  - create-nftsets.sh - служебный скрипт для создания nftset.conf из файлов со списками доменов (из source/)

## source
Содержит файлы со списками CIDR/доменов, на базе которых генерируются списки для маршрутизации.
Основные файлы. Они собираются вручную из других. 
  - wan-full.lst: сборный файл всех доменов, которые должны ходить напрямую без VPN
  - vpn-full.lst: сборный файл всех доменов, которые должны ходить через VPN
  - etc/nftables.d/wan-cidrs.lst: статические адреса WAN, включая DNS для .ru, .su и .рф
  - etc/nftables.d/vpn-cidrs.lst: сборный файл всех CIDR, которые должны ходить через VPN
wan-full.lst и vpn-full.lst используются для генерации nftset.conf скриптом create-nftsets.sh

Доп. файлы, информативные
  - vpn-cidr-apple-facetime.lst - списки IP для работы сервисов apple
  - vpn-cidr-claude.lst - списки IP для работы claude code
  - vpn-cidr-telegram.lst - списки ip для работы telegram
  - wan-vpnwatchers.lst - список российских сайтов из новостей о запрете к ним доступа через VPN. 

Источники (не полный список, т.к. вручную тоже добавляю)
 - https://github.com/hydraponique/roscomvpn-geosite/
 - https://github.com/itdoginfo/allow-domains/


# install-kpbr.sh - kpbr Installation Script

Автоматический скрипт установки и настройки Dnsmasq-full для OpenWrt 24.10.2 для поддержки маршрутизации по доменам. 
Использует два списка. 
  - WAN - для маршрутизации напрямую, 
  - VPN - для маршрутизации через интерфейс VPN.
Список IP и доменных имен берется из приложенных nftset.conf, vpn-cidrs.lst и wan-cidrs.lst.

VPN- и WAN-интерфейсы определяются автоматически через `ubus call network.interface dump`:
  - VPN-кандидат: интерфейс с `proto` = `wgserver|wgclient|wireguard|openvpn|amnezia` или l3-устройством `amneziawg|awg|wg|tun|sing`.
  - WAN-кандидат: интерфейс с default-маршрутом (`0.0.0.0/0`).
  - Если кандидат один — используется он. Если несколько — установка падает с подсказкой задать переменную `VPN_INTERFACE` / `WAN_INTERFACE` в начале скрипта. По умолчанию `VPN_INTERFACE="amneziawg"`, `WAN_INTERFACE=""` (автоопределение).

## HOWTO обновляем роутер
1. Ставим прошивку openwrt. Зависит от роутера.
3. Ставим скриптом AmneziaWG 
	`sh <(wget -O - https://raw.githubusercontent.com/Slava-Shchipunov/awg-openwrt/refs/heads/master/amneziawg-install.sh)`
4. Вручную настраиваем и включаем WiFi, создаем awg интерфейс с именем `amneziawg` и импортируем настройки awg. 
5. Накатить install-kpbr.sh
	`sh <(wget -O - https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/install-kpbr.sh)`

## Что делает скрипт

1. ✅ Удаляет dnsmasq и ставит dnsmasq-full
2. ✅ Создает nftset для VPN и WAN списков доменов
3. ✅ Настраивает dnsmasq для автоматического добавления доменов в nftset
4. ✅ Настраивает маркировку пакетов через nftables
5. ✅ Создает таблицы маршрутизации (vpnroute, wanroute)
6. ✅ Настраивает правила маршрутизации с автозапуском
7. ✅ Добавляет известные геоблок или заблокированные CIDR в nftset

## Требования

- OpenWrt 24.10.2
- Настроенный и поднятый VPN интерфейс (по умолчанию ожидается `amneziawg`; иначе скрипт попробует автоопределить единственный VPN или попросит задать `VPN_INTERFACE`)
- Поднятый WAN интерфейс с default-маршрутом (автоопределяется; при нескольких кандидатах нужно задать `WAN_INTERFACE`)
- Доступ к репозиторию с файлами `nftset.conf` и `vpn-cirds.lst` (можно вручную сохранить)

## Установка

```bash
wget -qO- https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/install-kpbr.sh | sh
```

или скачать все и запустить

```bash
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/install-kpbr.sh
mkdir -p /etc/dnsmasq.d /etc/nftables.d
wget -O /etc/dnsmasq.d/nftset.conf    https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/etc/dnsmasq.d/nftset.conf
wget -O /etc/nftables.d/vpn-cidrs.lst https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/etc/nftables.d/vpn-cidrs.lst
wget -O /etc/nftables.d/wan-cidrs.lst https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/etc/nftables.d/wan-cidrs.lst
chmod +x install-kpbr.sh
./install-kpbr.sh
```

Также можно скачать остальные скрипты
```bash
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/test-kpbr.sh
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/update-kpbr.sh
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/uninstall-kpbr.sh
chmod +x test-kpbr.sh
chmod +x update-kpbr.sh
chmod +x uninstall-kpbr.sh
```

## Структура файлов после установки
```
/etc/
├── nftables.d/
│   ├── sets.nft          # NFT sets для доменов
│   ├── rules.nft         # Правила маркировки пакетов
│   └── vpn-cirds.lst     # Список CIDR для маршрутиации через vpn
├── dnsmasq.d/
│   └── nftset.conf       # Список доменов для nftset
├── iproute2/
│   └── rt_tables         # Таблицы маршрутизации
├── hotplug.d/
│   └── iface/
│       └── 25-firewall-user  # Автозапуск правил
└── firewall.user         # Скрипт firewall включает правила маршрутизации и добавляет CIDR
```

## Конфигурация

Переменная окружения `KPBR_CHANNEL` выбирает ветку для загрузки конфигураций и списков. Если переменная не задана, используется `main`. Допустимы только `main` и `dev`. При пустом или неизвестном значении скрипт завершится с ошибкой.

Примеры запуска локальных скриптов с данными из `dev`:

```sh
KPBR_CHANNEL=dev sh install-kpbr.sh
KPBR_CHANNEL=dev sh update-kpbr.sh
```

Выбор действует только на указанный запуск. Чтобы скачать и сам скрипт из `dev`, укажите эту ветку также в URL:

```sh
wget -qO- https://raw.githubusercontent.com/kozian/kpbr/refs/heads/dev/update-kpbr.sh | KPBR_CHANNEL=dev sh
```

Если нужно изменить настройки, отредактируйте переменные в начале скрипта:

```bash
# Откуда скачивать nftset и CIDR файлы
REPO_URL="https://raw.githubusercontent.com/kozian/kpbr/refs/heads/${KPBR_CHANNEL}"
NFTSET_PATH="/etc/dnsmasq.d/nftset.conf"
CIDR_PATH="/etc/nftables.d/vpn-cidrs.lst"
WAN_CIDR_PATH="/etc/nftables.d/wan-cidrs.lst"
DNS_PATH="/etc/dnsmasq.d/dns-servers.conf"

# Имя VPN-интерфейса (как в /etc/config/network). Пустое значение — автоопределение.
VPN_INTERFACE="amneziawg"
# Имя WAN-интерфейса. Пустое значение — автоопределение по наличию default-маршрута.
WAN_INTERFACE=""
```

Логика разрешения интерфейсов в `configure_routing_rules`:
  - Если переменная задана и совпадает с найденным кандидатом — используется явно заданное значение.
  - Если переменная пустая и найден ровно один кандидат — он подставляется автоматически.
  - Если кандидатов нет или несколько — установка прерывается с сообщением, какое значение нужно задать.

Сгенерированный `/etc/firewall.user` в момент срабатывания (при старте firewall и hotplug-событиях интерфейсов) проверяет существование заданных интерфейсов через `ubus call network.interface.<name> status`:
  - Если интерфейс отсутствует — печатает ошибку в stderr и **не добавляет** соответствующее `fwmark` правило (0x1 для VPN, 0x2 для WAN), остальное продолжает работать.
  - `WAN_GW` и l3-устройства (`VPN_DEVICE`, `WAN_DEVICE`) определяются на лету из ответа `ubus`, поэтому при смене шлюза/устройства WAN перенастройка не требуется.

## Проверка работы

После установки проверьте настройки:

Можно проверить скриптом из репы
```bash
sh <(wget -O - https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/test-kpbr.sh)
```

Или вручную 
1. Проверка настройки nft 
  - nftset должны обе быть, будут наполняться по мерее использования. 
  - chain mangle_prerouting должен содержать правила маркировки для обоих сетов
  - если что-то не так - смотрим /etc/nftables.d/ set.nft rules.nft

```bash
nft list set inet fw4 vpn_domain_set
nft list set inet fw4 wan_domain_set
nft list chain inet fw4 mangle_prerouting
```

2. ip rules должны показывать лукапы из wanroute и vpnroute по маркировкам. Если нет - /etc/firewall.user смотрим наличие правил.
```bash
ip rule show
```

3. таблицы маршрутизации должны содержать default записи.
  - vpnroute на l3-устройство VPN-интерфейса (по умолчанию `amneziawg`)
  - wanroute на l3-устройство WAN-интерфейса и gateway вышестоящего роутера\провайдера
  - если что-то отсутствует — смотрим `/etc/firewall.user`. В шапке файла указаны `VPN_INTERFACE` и `WAN_INTERFACE`, по которым через `ubus` определяются устройство и шлюз. При неверном/отсутствующем интерфейсе скрипт выведет `[kPBR] ERROR: ... not found` в системный лог и не добавит fwmark-правило.

```bash
ip route show table vpnroute
ip route show table wanroute
```

4. Проверяем корректность конфигураций dnsmasq
  - важно! Если применить нерабочую конфигурацию - dnsmasq упадет и вы потеряете DHCP. Нужно будет явно указать IP для wifi\lan соединения на компе чтобы подключиться. 
  - скрипты установки и апдейта проверяют это перед применением. 
  - важно - проверять все конфиги. В нашем случае самое важное - nftset.conf, т.к. наличие там кривых имен может поломать сервис.

```bash
dnsmasq --test
dnsmasq --test --conf-file=/etc/dnsmasq.d/nftset.conf
dnsmasq --test --conf-file=/etc/dnsmasq.d/dns-servers.conf
```

5. Проверить работу PBR можно через echo-сервисы. 
  - Для теста можно использовать ip.kozian.cc - добавлен в список VPN
  - Сервисы ifconfig.io\ifconfig.me и некоторые другие чекеры добавлены в список WAN, чтобы не давать палить VPN. 
  - Важно! Curl не сработает с самого роутера. На нем запросы не идут через prerouting и не маркируются.

```bash
`curl https://ifconfig.me`  - должен показать IP WAN
`curl https://ip.kozian.cc` - должен показать IP VPN
```

## Автоматическое обновление

Скрипт `update-kpbr.sh` позволяет автоматически обновлять конфигурационные файлы из репозитория.

### Что делает скрипт обновления

- 📥 Скачивает новые версии файлов `nftset.conf`, `vpn-cidrs.lst`, `wan-cidrs.lst` и `dns-servers.conf` из репозитория
- 🔍 Проверяет наличие изменений (если изменений нет - выходит)
- 💾 Создает резервные копии текущих файлов с временной меткой
- 🔄 Обновляет файлы
- ✅ Валидирует конфигурацию (тест dnsmasq + выполнение firewall.user)
- ⚠️ В случае ошибок - откатывается к предыдущей версии
- 📝 Логирует все действия в `/var/log/kpbr-update.log`

### Ручной запуск
```bash
sh <(wget -O - https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/update-kpbr.sh)
```

### Настройка автоматического обновления через cron

1. Скачать скрипт
```bash
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/update-kpbr.sh
chmod +x update-kpbr.sh
```

2. Настроить cron
  - Переходим в веб-консоль, раздел `System` (`Система`) > [Scheduled Tasks (Планировщик)](http://192.168.1.1/cgi-bin/luci/admin/system/crontab)
  - Вставить cron-строку по желаемой частоте обновлений (ниже)
  - `Save` (`Сохранить`)

Также можно на самом роутере через `crontab -e`

3. примеры строк для регулярного обновления
```bash
# Проверка обновлений каждый день в 3:00 ночи
0 3 * * * /root/update-kpbr.sh >> /var/log/kpbr-update.log 2>&1

# Проверка обновлений каждые 6 часов
0 */6 * * * /root/update-kpbr.sh >> /var/log/kpbr-update.log 2>&1

# Проверка обновлений каждую неделю в воскресенье в 2:00
0 2 * * 0 /root/update-kpbr.sh >> /var/log/kpbr-update.log 2>&1
```

**Примечание:** Убедитесь, что путь к скрипту корректный. В примерах выше используется `/root/update-kpbr.sh`.

### Проверка логов обновления

```bash
# Просмотр лога обновлений
cat /var/log/kpbr-update.log
```

### Переход на статический список WAN

На старой установке запустите новую версию `update-kpbr.sh`, чтобы скачать `wan-cidrs.lst`. Затем один раз добавьте в конец `/etc/firewall.user` следующий блок и выполните `/etc/firewall.user`. При новой установке этот блок создаётся автоматически.

```sh
while IFS= read -r ELEMENT || [ -n "$ELEMENT" ]; do
    [ -n "$ELEMENT" ] || continue
    nft add element inet fw4 wan_domain_set { "${ELEMENT}" timeout never }
done < /etc/nftables.d/wan-cidrs.lst
```

### Резервные копии

Скрипт автоматически создает резервные копии перед обновлением:

- `/etc/dnsmasq.d/backups/nftset.conf_YYYYMMDD_HHMMSS.bak`
- `/etc/dnsmasq.d/backups/dns-servers.conf_YYYYMMDD_HHMMSS.bak`
- `/etc/nftables.d/backups/vpn-cidrs.lst_YYYYMMDD_HHMMSS.bak`
- `/etc/nftables.d/backups/wan-cidrs.lst_YYYYMMDD_HHMMSS.bak`

Хранятся последние 5 резервных копий для каждого файла. Старые копии автоматически удаляются.

### Ручной откат к резервной копии

Если нужно вернуться к предыдущей версии вручную:

```bash
# Посмотреть доступные резервные копии
ls -la /etc/dnsmasq.d/backups/*.bak
ls -la /etc/nftables.d/backups/*.bak

# Восстановить из резервной копии (замените TIMESTAMP на нужную дату)
cp /etc/dnsmasq.d/backups/nftset.conf_TIMESTAMP.bak /etc/dnsmasq.d/nftset.conf
cp /etc/dnsmasq.d/backups/dns-servers.conf_TIMESTAMP.bak /etc/dnsmasq.d/dns-servers.conf
cp /etc/nftables.d/backups/vpn-cidrs.lst_TIMESTAMP.bak /etc/nftables.d/vpn-cidrs.lst
cp /etc/nftables.d/backups/wan-cidrs.lst_TIMESTAMP.bak /etc/nftables.d/wan-cidrs.lst

# Перезапустить сервисы
/etc/init.d/dnsmasq restart
/etc/firewall.user
```

## Troubleshooting

### Ошибка: "No WAN interface with default route detected" / "No active VPN interface detected"

Установка автоопределяет интерфейсы по `ubus call network.interface dump`. Проверьте:
```bash
ubus call network.interface dump | jsonfilter -e '@.interface[*].interface'
ip route
```
Убедитесь, что VPN поднят (`up: true`) и у WAN есть default route. Если интерфейсов несколько и скрипт сообщает `Multiple ... interfaces detected: ...`, задайте нужное значение в начале `install-kpbr.sh`:
```bash
VPN_INTERFACE="amneziawg"   # имя как в /etc/config/network
WAN_INTERFACE="wan"
```

### `[kPBR] ERROR: VPN/WAN interface '...' not found` при срабатывании firewall.user

Имя интерфейса, прописанное в `/etc/firewall.user`, не отвечает в `ubus call network.interface.<name> status`. Возможные причины: интерфейс переименован, удалён или ещё не поднят. Поправьте значения `VPN_INTERFACE` / `WAN_INTERFACE` в шапке `/etc/firewall.user` и выполните `/etc/firewall.user`.

### Ошибка: "Failed to download nftset list"

Проверьте доступность репозитория:
```bash
wget https://raw.githubusercontent.com/kozian/kpbr/refs/heads/main/etc/dnsmasq.d/nftset.conf
```

### Ошибка при установке dnsmasq-full

Возможно нужно больше места. Проверьте:
```bash
df -h
```

### Обновление не работает

Проверьте лог для деталей:
```bash
cat /var/log/kpbr-update.log
```

Убедитесь, что скрипт имеет права на выполнение:
```bash
chmod +x /root/update-kpbr.sh
```

## Удаление

Для отката изменений:

```bash
# Удалить созданные файлы
rm -f /etc/nftables.d/sets.nft
rm -f /etc/nftables.d/rules.nft
rm -f /etc/dnsmasq.d/nftset.conf
rm -f /etc/firewall.user
rm -f /etc/hotplug.d/iface/25-firewall-user

# Удалить правила из rt_tables
sed -i '/vpnroute/d' /etc/iproute2/rt_tables
sed -i '/wanroute/d' /etc/iproute2/rt_tables

# Удалить правила маршрутизации
ip rule del fwmark 0x1 lookup vpnroute
ip rule del fwmark 0x2 lookup wanroute

# Перезапустить сервисы
/etc/init.d/firewall restart
/etc/init.d/dnsmasq restart
```

## Лицензия

Скрипт распространяется "как есть" без каких-либо гарантий.
Сделано с помощью claude code.
