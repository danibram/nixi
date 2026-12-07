import os
import requests
import time
from prometheus_client import start_http_server, Gauge

TASMOTA_IP = os.environ["TASMOTA_IP"]
USER = os.environ["TASMOTA_USER"]
PASS = os.environ["TASMOTA_PASS"]
ADDR = os.environ.get("EXPORTER_ADDR", "127.0.0.1")
PORT = int(os.environ.get("EXPORTER_PORT", "8000"))
DEVICE_NAME = os.environ.get("DEVICE_NAME", "tasmota")

power_gauge = Gauge('tasmota_power_watts', 'Active power', ['device'])
voltage_gauge = Gauge('tasmota_voltage_volts', 'Voltage', ['device'])
current_gauge = Gauge('tasmota_current_amps', 'Current', ['device'])
total_energy_gauge = Gauge('tasmota_energy_total_kwh', 'Total energy', ['device'])
temperature_gauge = Gauge('tasmota_temperature_celsius','Device temperature',['device'])

def fetch_tasmota_data():
    url = f"http://{TASMOTA_IP}/cm"
    params = {
        'user': USER,
        'password': PASS,
        'cmnd': 'Status 8'
    }

    try:
        response = requests.get(url, params=params, timeout=5)
        response.raise_for_status()
        data = response.json()

        energy = data['StatusSNS']['ENERGY']
        temperature = data['StatusSNS']['ANALOG']['Temperature']

        temperature_gauge.labels(device=DEVICE_NAME).set(temperature)
        power_gauge.labels(device=DEVICE_NAME).set(energy['Power'])
        voltage_gauge.labels(device=DEVICE_NAME).set(energy['Voltage'])
        current_gauge.labels(device=DEVICE_NAME).set(energy['Current'])
        total_energy_gauge.labels(device=DEVICE_NAME).set(energy['Total'])

    except Exception as e:
        # The exception text contains the request URL with the password.
        print(f"Could not read {TASMOTA_IP}: {type(e).__name__}", flush=True)

if __name__ == "__main__":
    start_http_server(PORT, addr=ADDR)
    while True:
        fetch_tasmota_data()
        time.sleep(30)
