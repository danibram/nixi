#!/usr/bin/env bash
# Script para verificar estado de discos (SATA, SAS y NVMe)
# Requiere: smartctl, lsblk, hdparm, sudo

echo -e "\e[1;34m━━━ ESTADO DE DISCOS EN ${HOST_NAME} ━━━\e[0m"
echo ""

# Detectar todos los dispositivos (SATA, SAS, NVMe)
for dev in $(sudo smartctl --scan | awk '{print $1}'); do
  DEV_NAME=$(basename "$dev")

  # Detectar estado de power ANTES de consultar SMART (para no despertar el disco)
  if [[ "$DEV_NAME" == nvme* ]]; then
    # NVMe siempre está "activo" (no tienen standby tradicional)
    POWER_STATE="⚡ activo"
    PCOLOR="\e[32m"
  else
    # Detectar si es SSD (rotational=0) o HDD (rotational=1)
    ROTATIONAL=$(cat /sys/block/"$DEV_NAME"/queue/rotational 2>/dev/null || true)

    if [[ "$ROTATIONAL" == "0" ]]; then
      # SSD: no tiene standby tradicional, siempre activo
      POWER_STATE="⚡ activo (SSD)"
      PCOLOR="\e[32m"
    else
      # HDD: usar hdparm para ver si está durmiendo
      POWER_RAW=$(sudo hdparm -C "$dev" 2>/dev/null | grep "drive state" | awk '{print $NF}' || true)
      case "$POWER_RAW" in
        standby)
          POWER_STATE="💤 standby"
          PCOLOR="\e[34m"
          ;;
        active/idle|active)
          POWER_STATE="⚡ activo"
          PCOLOR="\e[32m"
          ;;
        *)
          POWER_STATE="? $POWER_RAW"
          PCOLOR="\e[90m"
          ;;
      esac
    fi
  fi

  # Solo consultar SMART si el disco está activo (para no despertarlo)
  # SSDs siempre se consultan porque no tienen spindown
  if [[ "$POWER_STATE" == *"standby"* && "$ROTATIONAL" != "0" ]]; then
    # Disco durmiendo - no consultar SMART para no despertarlo
    MODEL="(disco en standby)"
    SERIAL="-"
    CAPACITY="-"
    TEMP="zzz"
    TEMP_DISPLAY="💤"
    TCOLOR="\e[34m"
    HEALTH="-"
    HCOLOR="\e[90m"
  else
    INFO=$(sudo smartctl -i "$dev" || true)
    # smartctl exits non-zero when an attribute fails, which is when this matters.
    ATTRS=$(sudo smartctl -A "$dev" || true)

    # Modelo: NVMe usa "Model Number", SATA usa "Device Model"
    MODEL=$(echo "$INFO" | grep -E "Device Model|Model Number" | head -1 | sed 's/.*: *//' || true)

    # Serial
    SERIAL=$(echo "$INFO" | grep "Serial Number" | sed 's/Serial Number: *//' || true)

    # Capacidad del disco
    CAPACITY=$(echo "$INFO" | grep "User Capacity" | sed 's/.*\[//' | sed 's/\]//' | sed 's/ //g' || true)
    [ -z "$CAPACITY" ] && CAPACITY=$(echo "$INFO" | grep -E "Total NVM Capacity|Size/Capacity" | head -1 | sed 's/.*\[//' | sed 's/\]//' | sed 's/ //g' || true)

    # Temperatura
    TEMP=$(echo "$ATTRS" | grep -E "^194|Temperature_Celsius" | awk '{print $10}' | grep -o '[0-9]\+' | head -n1 || true)
    [ -z "$TEMP" ] && TEMP=$(echo "$ATTRS" | grep "^Temperature:" | awk '{print $2}' || true)
    [ -z "$TEMP" ] && TEMP=$(echo "$ATTRS" | grep "Current Drive Temperature" | awk '{print $4}' | grep -o '[0-9]\+' || true)
    [ -z "$TEMP" ] && TEMP="N/A"

    # Salud
    HEALTH=$( { sudo smartctl -H "$dev" || true; } | grep -E "test result|SMART Health Status" | awk '{print $NF}' || true)

    # Color según temperatura
    if [ "$TEMP" != "N/A" ]; then
      TCOLOR="\e[32m"
      [ "$TEMP" -gt 50 ] && TCOLOR="\e[33m"
      [ "$TEMP" -gt 54 ] && TCOLOR="\e[31m"
      TEMP_DISPLAY="${TEMP}°C"
    else
      TCOLOR="\e[90m"
      TEMP_DISPLAY="N/A"
    fi

    # Color según salud
    HCOLOR="\e[32m"
    [ "$HEALTH" != "PASSED" ] && HCOLOR="\e[31m"
  fi

  # Para NVMe, el dispositivo de bloque es nvme0n1 (no nvme0)
  if [[ "$DEV_NAME" == nvme* ]]; then
    BLOCK_DEV="${DEV_NAME}n1"
  else
    BLOCK_DEV="$DEV_NAME"
  fi

  # Header del disco
  echo -e "\e[1;37m$dev\e[0m  $MODEL  ${PCOLOR}${POWER_STATE}\e[0m"
  echo -e "  Serial: \e[33m$SERIAL\e[0m  Size: $CAPACITY  Temp: ${TCOLOR}${TEMP_DISPLAY}\e[0m  Health: ${HCOLOR}${HEALTH}\e[0m"

  # Obtener particiones, UUIDs y puntos de montaje
  if [ -b "/dev/$BLOCK_DEV" ]; then
    PARTS=$(lsblk -ln -o NAME,SIZE,UUID,MOUNTPOINT "/dev/$BLOCK_DEV" 2>/dev/null | tail -n +2 || true)
    if [ -n "$PARTS" ]; then
      echo -e "  \e[90m┌─────────────┬──────────────────────────────────────┬─────────────────────┐\e[0m"
      echo -e "  \e[90m│\e[0m \e[1mPARTICIÓN\e[0m   \e[90m│\e[0m \e[1mUUID\e[0m                                   \e[90m│\e[0m \e[1mMONTAJE\e[0m             \e[90m│\e[0m"
      echo -e "  \e[90m├─────────────┼──────────────────────────────────────┼─────────────────────┤\e[0m"
      while IFS= read -r line; do
        PART_NAME=$(echo "$line" | awk '{print $1}')
        PART_UUID=$(echo "$line" | awk '{print $3}')
        PART_MOUNT=$(echo "$line" | awk '{$1=$2=$3=""; print $0}' | sed 's/^ *//')

        [ -z "$PART_UUID" ] && PART_UUID="-"
        [ -z "$PART_MOUNT" ] && PART_MOUNT="\e[90m(sin montar)\e[0m" || PART_MOUNT="\e[36m$PART_MOUNT\e[0m"

        printf "  \e[90m│\e[0m %-11s \e[90m│\e[0m %-36s \e[90m│\e[0m %-29b \e[90m│\e[0m\n" \
          "$PART_NAME" "$PART_UUID" "$PART_MOUNT"
      done <<< "$PARTS"
      echo -e "  \e[90m└─────────────┴──────────────────────────────────────┴─────────────────────┘\e[0m"
    else
      echo -e "  \e[90m(sin particiones)\e[0m"
    fi
  else
    echo -e "  \e[90m(dispositivo de bloque no encontrado)\e[0m"
  fi
  echo ""
done

# Mostrar también pools ZFS si existen
if command -v zpool &> /dev/null; then
  POOLS=$(zpool list -H -o name 2>/dev/null || true)
  if [ -n "$POOLS" ]; then
    echo -e "\e[1;34m━━━ POOLS ZFS ━━━\e[0m"
    echo ""
    zpool list
    echo ""
  fi
fi
