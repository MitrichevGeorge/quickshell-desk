import json
import pwd
import sys
import time

from xray_traffic import Meter

try:
    pwd.getpwnam("xray")
except KeyError:
    sys.exit(42)

meter = Meter()
while True:
    sample = meter.sample()
    print(json.dumps(sample), flush=True)
    time.sleep(1)
