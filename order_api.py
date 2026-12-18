import json
import re
import sqlite3
from contextlib import closing
from getpass import getpass
from hmac import compare_digest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


DATABASE_PATH = Path(__file__).with_name("print_orders.db")
PRICE_PER_PAGE_BAISA = 50
MAX_REQUEST_BYTES = 16384


def initialize_database():
    with closing(sqlite3.connect(DATABASE_PATH)) as database, database:
        database.execute("""
            CREATE TABLE IF NOT EXISTS print_orders (
                id INTEGER PRIMARY KEY,
                request_id TEXT NOT NULL UNIQUE,
                username TEXT NOT NULL,
                document_name TEXT NOT NULL,
                pages INTEGER NOT NULL CHECK (pages BETWEEN 1 AND 9999),
                copies INTEGER NOT NULL CHECK (copies BETWEEN 1 AND 9999),
                total_baisa INTEGER NOT NULL
            )
        """)
        database.execute("""
            CREATE TABLE IF NOT EXISTS deleted_print_orders (
                id INTEGER PRIMARY KEY,
                request_id TEXT NOT NULL UNIQUE
            )
        """)


def print_details(data):
    document_name = data.get("document_name")
    pages = data.get("pages")
    copies = data.get("copies")
    if (
        not isinstance(document_name, str)
        or not document_name.strip()
        or type(pages) is not int
        or type(copies) is not int
        or not 1 <= pages <= 9999
        or not 1 <= copies <= 9999
    ):
        return None
    return document_name.strip(), pages, copies, pages * copies * PRICE_PER_PAGE_BAISA


class OrderHandler(BaseHTTPRequestHandler):
    def send_json(self, status, data):
        body = json.dumps(data).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_order_json(self):
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if 0 < length <= MAX_REQUEST_BYTES:
                data = json.loads(self.rfile.read(length))
                if isinstance(data, dict):
                    return data
        except (ValueError, RecursionError):
            pass
        self.send_json(400, {"error": "Expected a valid JSON order."})
        return None

    def require_admin(self):
        supplied_pin = self.headers.get("X-Admin-Pin", "").encode("utf-8")
        if compare_digest(supplied_pin, self.server.admin_pin):
            return True
        self.send_json(403, {"error": "Incorrect admin PIN."})
        return False

    def get_order_id(self):
        match = re.fullmatch(r"/orders/([1-9][0-9]{0,18})", self.path)
        if match is not None and int(match[1]) <= 2**63 - 1:
            return int(match[1])
        self.send_json(404, {"error": "Order not found."})
        return None

    def do_GET(self):
        if self.path == "/health":
            self.send_json(200, {"status": "ok"})
            return

        if self.path != "/orders":
            self.send_json(404, {"error": "Endpoint not found."})
            return

        if not self.require_admin():
            return

        try:
            with closing(sqlite3.connect(DATABASE_PATH)) as database:
                database.row_factory = sqlite3.Row
                rows = database.execute("""
                    SELECT id, username, document_name, pages, copies, total_baisa
                    FROM print_orders
                    ORDER BY id DESC
                """).fetchall()
        except sqlite3.Error:
            self.log_error("Could not load print orders.")
            self.send_json(500, {"error": "Could not load print orders."})
            return

        self.send_json(200, {"orders": [dict(row) for row in rows]})

    def do_POST(self):
        if self.path != "/orders":
            self.send_json(404, {"error": "Endpoint not found."})
            return

        data = self.read_order_json()
        if data is None:
            return

        request_id = data.get("request_id")
        username = data.get("username")
        details = print_details(data)
        if (
            not isinstance(request_id, str)
            or not 1 <= len(request_id) <= 64
            or not isinstance(username, str)
            or not username.strip()
            or details is None
        ):
            self.send_json(400, {"error": "Check the order details."})
            return

        order = (username.strip(), *details)
        try:
            with closing(sqlite3.connect(DATABASE_PATH)) as database, database:
                inserted = database.execute("""
                    INSERT INTO print_orders
                        (id, request_id, username, document_name, pages, copies, total_baisa)
                    SELECT MAX(
                        COALESCE((SELECT MAX(id) FROM print_orders), 0),
                        COALESCE((SELECT MAX(id) FROM deleted_print_orders), 0)
                    ) + 1, ?, ?, ?, ?, ?, ?
                    WHERE NOT EXISTS (
                        SELECT 1 FROM deleted_print_orders WHERE request_id = ?
                    )
                    ON CONFLICT(request_id) DO NOTHING
                """, (request_id, *order, request_id)).rowcount == 1
                saved = database.execute("""
                    SELECT id, username, document_name, pages, copies, total_baisa
                    FROM print_orders
                    WHERE request_id = ?
                """, (request_id,)).fetchone()
        except sqlite3.Error:
            self.log_error("Could not save print order.")
            self.send_json(500, {"error": "Could not save the order."})
            return

        if saved is None:
            self.send_json(410, {"error": "This order was deleted."})
            return
        order_id, *saved_order = saved
        if not inserted and tuple(saved_order[:4]) != order[:4]:
            self.send_json(409, {"error": "Order reference is already in use."})
            return

        self.send_json(201 if inserted else 200, {
            "id": order_id,
            "total_baisa": saved_order[4],
        })

    def do_PUT(self):
        order_id = self.get_order_id()
        if order_id is None or not self.require_admin():
            return

        data = self.read_order_json()
        if data is None:
            return
        details = print_details(data)
        if details is None:
            self.send_json(400, {"error": "Check the order details."})
            return

        try:
            with closing(sqlite3.connect(DATABASE_PATH)) as database, database:
                database.row_factory = sqlite3.Row
                updated = database.execute("""
                    UPDATE print_orders
                    SET document_name = ?, pages = ?, copies = ?, total_baisa = ?
                    WHERE id = ?
                    RETURNING id, username, document_name, pages, copies, total_baisa
                """, (*details, order_id)).fetchall()
        except sqlite3.Error:
            self.log_error("Could not update print order.")
            self.send_json(500, {"error": "Could not update print order."})
            return

        if not updated:
            self.send_json(404, {"error": "Order not found."})
            return
        self.send_json(200, {"order": dict(updated[0])})

    def do_DELETE(self):
        order_id = self.get_order_id()
        if order_id is None or not self.require_admin():
            return

        try:
            with closing(sqlite3.connect(DATABASE_PATH)) as database, database:
                removed = database.execute("""
                    DELETE FROM print_orders WHERE id = ? RETURNING request_id
                """, (order_id,)).fetchall()
                if removed:
                    database.execute("""
                        INSERT INTO deleted_print_orders (id, request_id)
                        VALUES (?, ?)
                    """, (order_id, removed[0][0]))

                # Keep order numbers reserved and make a repeated DELETE safe.
                deleted = database.execute("""
                    SELECT 1 FROM deleted_print_orders WHERE id = ?
                """, (order_id,)).fetchone()
        except sqlite3.Error:
            self.log_error("Could not delete print order.")
            self.send_json(500, {"error": "Could not delete print order."})
            return

        if deleted is None:
            self.send_json(404, {"error": "Order not found."})
            return
        self.send_json(200, {"deleted_id": order_id})


if __name__ == "__main__":
    while True:
        admin_pin = getpass("Choose a 4-digit demo admin PIN: ").strip()
        if len(admin_pin) == 4 and admin_pin.isascii() and admin_pin.isdecimal():
            break
        print("Enter exactly four digits (0–9).", flush=True)

    initialize_database()
    with ThreadingHTTPServer(("127.0.0.1", 8765), OrderHandler) as server:
        server.admin_pin = admin_pin.encode("utf-8")
        print("Print Order API is running at http://127.0.0.1:8765", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
