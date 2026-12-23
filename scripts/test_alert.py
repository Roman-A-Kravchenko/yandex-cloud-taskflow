"""Send bounded test requests to the explicit ALB test route in this Terraform state only."""
from http.client import HTTPConnection
from ipaddress import IPv4Address
from pathlib import Path
import subprocess
import time
from urllib.parse import urlsplit


def main():
    directory = Path(__file__).resolve().parents[1] / "terraform"
    url = subprocess.check_output(["terraform", "output", "-raw", "application_url"],
                                  cwd=directory, text=True).strip()
    host = IPv4Address(urlsplit(url).hostname)
    if not host.is_global or url != "http://" + str(host):
        raise SystemExit("Expected the public IPv4 address of the deployment")
    for number in range(90):
        conn = HTTPConnection(str(host), timeout=5)
        try:
            conn.request("GET", "/_taskflow_test_503")
            response = conn.getresponse()
            if response.status != 503 or response.read(256).strip() != b"TaskFlow alert drill":
                raise SystemExit("Test route inactive or unexpected response. Stopping.")
        finally:
            conn.close()
        if (number + 1) % 10 == 0:
            print(f"{number + 1}/90 HTTP 503", flush=True)
        if number < 89:
            time.sleep(2)
    print("Traffic stopped. Disable the test route and verify recovery.")


if __name__ == "__main__":
    main()
