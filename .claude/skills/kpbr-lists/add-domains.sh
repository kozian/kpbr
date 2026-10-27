#!/bin/bash
#
# add-domains.sh — добавление доменов в source/vpn-full.lst и source/wan-full.lst
#
# Запускается НА ДЕВ-МАШИНЕ (bash), не на роутере.
#
#   ./add-domains.sh --vpn figma.com coub.com        - добавить в VPN-лист
#   ./add-domains.sh --wan gosuslugi.ru              - добавить в WAN-лист
#   ./add-domains.sh --vpn a.com b.net --wan c.ru    - в оба списка за один проход
#   ./add-domains.sh --dry-run --vpn figma.com       - только отчёт, файлы не меняются
#   ./add-domains.sh --check                         - аудит списков
#
# На вход принимается ТОЛЬКО чистое имя домена. Схема (https://), путь, порт,
# wildcard, пробелы и прочий мусор не исправляются — скрипт выходит с ошибкой
# и не трогает файлы. Единственная вольность: ВЕРХНИЙ регистр приводится
# к нижнему (DNS регистронезависим, а в списках принят нижний).
#
# Коды возврата:
#   0 - применено (или нечего применять)
#   1 - невалидный ввод или неверные аргументы, файлы не изменены
#   2 - конфликт vpn<->wan, требует решения человека

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
VPN_LST="$REPO_ROOT/source/vpn-full.lst"
WAN_LST="$REPO_ROOT/source/wan-full.lst"
NFTSET_GEN="$REPO_ROOT/create-nftsets.sh"

usage() { sed -n '3,21p' "$0" | sed 's/^# \{0,1\}//'; }
die()   { echo "Ошибка: $*" >&2; exit 1; }

list_path()  { if [ "$1" = vpn ]; then echo "$VPN_LST"; else echo "$WAN_LST"; fi; }
other_kind() { if [ "$1" = vpn ]; then echo wan; else echo vpn; fi; }

# --- валидация --------------------------------------------------------------

# Печатает причину в stdout и возвращает 1, если на входе не чистое имя домена.
why_invalid() {
    d="$1"
    case "$d" in
        '')            echo "пустая строка"; return 1 ;;
        *://*)         echo "содержит схему — нужно имя домена без http:// или https://"; return 1 ;;
        */*)           echo "содержит слэш — нужно имя домена без пути"; return 1 ;;
        *:*)           echo "содержит двоеточие — нужно имя домена без порта"; return 1 ;;
        *'*'*)         echo "содержит wildcard '*' — нужно само имя домена"; return 1 ;;
        *@*)           echo "содержит '@' — похоже на e-mail, а не на домен"; return 1 ;;
        *'?'*)         echo "содержит '?' — нужно имя домена без query-строки"; return 1 ;;
        *'#'*)         echo "содержит '#' — нужно имя домена без фрагмента"; return 1 ;;
        *'&'*|*=*)     echo "содержит '&' или '=' — нужно имя домена без параметров"; return 1 ;;
        *[[:space:]]*) echo "содержит пробельный символ"; return 1 ;;
        *_*)           echo "содержит подчёркивание — недопустимо в имени хоста"; return 1 ;;
        .*)            echo "начинается с точки"; return 1 ;;
        *.)            echo "заканчивается точкой"; return 1 ;;
        *..*)          echo "две точки подряд"; return 1 ;;
        -*|*-)         echo "начинается или заканчивается дефисом"; return 1 ;;
        *.*)           : ;;
        *)             echo "нет точки — это не доменное имя"; return 1 ;;
    esac

    if [ "${#d}" -gt 253 ]; then
        echo "длиннее 253 символов"; return 1
    fi

    # метки: [a-z0-9] с дефисами внутри. Последняя метка — либо только буквы (>=2),
    # либо punycode-зона xn--… (в wan-листе таких 18, например xn--p1ai)
    if ! printf '%s' "$d" | grep -qxE '[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*\.([a-z][a-z]+|xn--[a-z0-9-]*[a-z0-9])'; then
        echo "недопустимые символы или некорректная структура меток"; return 1
    fi

    for label in $(printf '%s' "$d" | tr '.' ' '); do
        if [ "${#label}" -gt 63 ]; then
            echo "метка '$label' длиннее 63 символов"; return 1
        fi
    done

    return 0
}

# --- поиск по спискам -------------------------------------------------------

escape_dots() { printf '%s' "$1" | sed 's/\./\\./g'; }

in_list() { grep -qixF "$2" "$1"; }

# Домен из списка, который уже покрывает $2 (т.е. $2 — его поддомен)
covering_parent() {
    f="$1"; rest="$2"
    while :; do
        rest="${rest#*.}"
        case "$rest" in *.*) ;; *) return 1 ;; esac
        if in_list "$f" "$rest"; then printf '%s' "$rest"; return 0; fi
    done
}

# Записи из списка, которые являются поддоменами $2 (станут избыточны)
children_of() { grep -iE "\.$(escape_dots "$2")\$" "$1" 2>/dev/null; }

# --- режим --check ----------------------------------------------------------

do_check() {
    rc=0
    echo "== Аудит списков kPBR =="
    for k in vpn wan; do
        f=$(list_path $k)
        echo
        echo "-- $k ($(grep -c . "$f") записей)"

        d=$(sort "$f" | uniq -di)
        if [ -n "$d" ]; then echo "  дубли:"; echo "$d" | sed 's/^/    /'; rc=2; fi

        u=$(grep -n '[A-Z]' "$f")
        if [ -n "$u" ]; then echo "  не в нижнем регистре:"; echo "$u" | sed 's/^/    /'; rc=2; fi

        b=$(grep -nvE '^[a-z0-9][a-z0-9.-]*\.([a-z][a-z]+|xn--[a-z0-9-]*[a-z0-9])$' "$f")
        if [ -n "$b" ]; then echo "  не проходит валидацию:"; echo "$b" | sed 's/^/    /'; rc=2; fi

        if ! sort -c "$f" 2>/dev/null; then echo "  список не отсортирован"; rc=2; fi

        red=""
        while IFS= read -r dom; do
            [ -n "$dom" ] || continue
            if p=$(covering_parent "$f" "$dom"); then red="$red$dom (покрыт $p)
"; fi
        done < "$f"
        if [ -n "$red" ]; then echo "  избыточные поддомены:"; printf '%s' "$red" | sed 's/^/    /'; rc=2; fi
    done

    echo
    echo "-- пересечение vpn/wan"
    sort -u "$VPN_LST" > "$REPO_ROOT/.kpbr_v.$$"
    sort -u "$WAN_LST" > "$REPO_ROOT/.kpbr_w.$$"
    x=$(comm -12 "$REPO_ROOT/.kpbr_v.$$" "$REPO_ROOT/.kpbr_w.$$")
    rm -f "$REPO_ROOT/.kpbr_v.$$" "$REPO_ROOT/.kpbr_w.$$"
    if [ -n "$x" ]; then echo "$x" | sed 's/^/    КОНФЛИКТ: /'; rc=2; else echo "    нет"; fi

    echo
    if [ $rc = 0 ]; then echo "Проблем не найдено."; else echo "Найдены проблемы (см. выше)."; fi
    return $rc
}

# --- разбор аргументов ------------------------------------------------------

DRY_RUN=false
CHECK=false
TARGET=""
VPN_IN=""
WAN_IN=""

if [ $# -eq 0 ]; then usage; exit 1; fi

for arg in "$@"; do
    case "$arg" in
        --vpn)                 TARGET=vpn ;;
        --wan)                 TARGET=wan ;;
        --dry-run|--dryrun|-n) DRY_RUN=true ;;
        --check)               CHECK=true ;;
        -h|--help)             usage; exit 0 ;;
        -*)                    die "неизвестная опция: $arg" ;;
        *)
            case "$TARGET" in
                vpn) VPN_IN="$VPN_IN $arg" ;;
                wan) WAN_IN="$WAN_IN $arg" ;;
                *)   die "домен '$arg' указан до --vpn/--wan" ;;
            esac
            ;;
    esac
done

if $CHECK; then do_check; exit $?; fi

[ -f "$VPN_LST" ] || die "не найден $VPN_LST"
[ -f "$WAN_LST" ] || die "не найден $WAN_LST"
[ -n "$VPN_IN$WAN_IN" ] || die "не передано ни одного домена"

# --- шаг 1: валидация всего ввода, до любых изменений -----------------------

BAD=0
for raw in $VPN_IN $WAN_IN; do
    low=$(printf '%s' "$raw" | tr 'A-Z' 'a-z')
    if reason=$(why_invalid "$low"); then :; else
        printf '  %-34s ОШИБКА: %s\n' "$raw" "$reason" >&2
        BAD=$((BAD+1))
    fi
done
if [ "$BAD" -gt 0 ]; then
    echo >&2
    echo "Невалидных записей: $BAD. Файлы не изменены." >&2
    echo "Нужно чистое имя домена, например: figma.com, dhl.de, sub.example.co.uk" >&2
    exit 1
fi

# --- шаг 2: классификация ---------------------------------------------------

ADD_VPN=""; ADD_WAN=""
DROP_VPN=""; DROP_WAN=""
CONFLICTS=0
SEEN=""

classify() {
    kind="$1"; raw="$2"
    f=$(list_path "$kind")
    ok=$(other_kind "$kind"); fo=$(list_path "$ok")

    dom=$(printf '%s' "$raw" | tr 'A-Z' 'a-z')
    note=""
    [ "$dom" != "$raw" ] && note=" (приведён к нижнему регистру)"

    case " $SEEN " in
        *" $kind:$dom "*)
            printf '  %-34s %s\n' "$raw" "ПРОПУСК: дубль в этом же вызове"; return ;;
    esac
    case " $SEEN " in
        *" $ok:$dom "*)
            printf '  %-34s %s\n' "$raw" "КОНФЛИКТ: в этом же вызове заявлен и в $ok"
            CONFLICTS=$((CONFLICTS+1)); return ;;
    esac
    SEEN="$SEEN $kind:$dom"

    if in_list "$fo" "$dom"; then
        printf '  %-34s %s\n' "$raw" "КОНФЛИКТ: уже в списке $ok"
        CONFLICTS=$((CONFLICTS+1)); return
    fi
    if p=$(covering_parent "$fo" "$dom"); then
        printf '  %-34s %s\n' "$raw" "КОНФЛИКТ: это поддомен $p, а $p лежит в списке $ok"
        CONFLICTS=$((CONFLICTS+1)); return
    fi

    if in_list "$f" "$dom"; then
        printf '  %-34s %s\n' "$raw" "уже есть в $kind$note"; return
    fi
    if p=$(covering_parent "$f" "$dom"); then
        printf '  %-34s %s\n' "$raw" "ПРОПУСК: уже покрыт записью $p в $kind"; return
    fi

    kids=$(children_of "$f" "$dom")
    if [ -n "$kids" ]; then
        printf '  %-34s %s\n' "$raw" "+ $dom$note; поглощает: $(echo $kids | tr '\n' ' ')"
        if [ "$kind" = vpn ]; then DROP_VPN="$DROP_VPN $kids"; else DROP_WAN="$DROP_WAN $kids"; fi
    else
        printf '  %-34s %s\n' "$raw" "+ $dom$note"
    fi

    if [ "$kind" = vpn ]; then ADD_VPN="$ADD_VPN $dom"; else ADD_WAN="$ADD_WAN $dom"; fi
}

if [ -n "$VPN_IN" ]; then
    echo "== VPN ($VPN_LST) =="
    for d in $VPN_IN; do classify vpn "$d"; done
fi
if [ -n "$WAN_IN" ]; then
    echo "== WAN ($WAN_LST) =="
    for d in $WAN_IN; do classify wan "$d"; done
fi

echo
n_vpn=$(echo $ADD_VPN | wc -w | tr -d ' ')
n_wan=$(echo $ADD_WAN | wc -w | tr -d ' ')
echo "Итого к добавлению: vpn=$n_vpn, wan=$n_wan; конфликтов: $CONFLICTS"

if [ "$CONFLICTS" -gt 0 ]; then
    echo "Конфликты автоматически не применяются — реши, в каком списке домен должен быть." >&2
fi

if $DRY_RUN; then
    echo "(--dry-run: файлы не изменены)"
    if [ "$CONFLICTS" -gt 0 ]; then exit 2; fi
    exit 0
fi

if [ "$n_vpn" = 0 ] && [ "$n_wan" = 0 ]; then
    echo "Нечего добавлять — файлы не изменены."
    if [ "$CONFLICTS" -gt 0 ]; then exit 2; fi
    exit 0
fi

# --- шаг 3: применение ------------------------------------------------------

apply_list() {
    kind="$1"; add="$2"; drop="$3"
    f=$(list_path "$kind")
    [ -z "$(echo $add)" ] && return

    tmp="$f.tmp.$$"
    {
        if [ -n "$(echo $drop)" ]; then
            pat="$f.pat.$$"
            for d in $drop; do printf '%s\n' "$d"; done > "$pat"
            grep -ivxF -f "$pat" "$f"
            rm -f "$pat"
        else
            # awk 1, а не cat: в .lst нет \n в конце файла, и cat отдал бы поток
            # без перевода строки — первый добавляемый домен приклеился бы
            # к последней записи списка
            awk 1 "$f"
        fi
        for d in $add; do printf '%s\n' "$d"; done
    } | grep . | sort -u > "$tmp"

    # в репозитории .lst-файлы без завершающего перевода строки — сохраняем конвенцию,
    # иначе git покажет лишний дифф на последней строке
    printf '%s' "$(cat "$tmp")" > "$f"
    rm -f "$tmp"
    echo "обновлён $f ($(grep -c . "$f") записей)"
}

apply_list vpn "$ADD_VPN" "$DROP_VPN"
apply_list wan "$ADD_WAN" "$DROP_WAN"

echo
echo "Пересоздаю nftset.conf..."
cd "$REPO_ROOT" || die "не могу перейти в $REPO_ROOT"
bash "$NFTSET_GEN" || die "create-nftsets.sh завершился с ошибкой"
echo "nftset.conf: $(grep -c . etc/dnsmasq.d/nftset.conf) строк"

if [ "$CONFLICTS" -gt 0 ]; then exit 2; fi
exit 0
