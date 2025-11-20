"""
retail_store_frontend.py
Improved CLI frontend for OnlineRetailStore:
- Full cart management (add/view/update/remove)
- Create Order from Cart (copies Cart_Item -> Order_Item so triggers run)
- Stored procedure + function usage
- User login + switch user (to demo varied DB privileges)
"""

import getpass
import sys
import mysql.connector
from mysql.connector import Error
from tabulate import tabulate

# -------------------------
# 1) Database connection (login prompt supports varied users)
# -------------------------
def connect_db():
    """Prompt for DB username/password and connect to OnlineRetailStore."""
    print("\n🔐 Login to OnlineRetailStore Database")
    print("Available accounts: root / store_admin / store_viewer")
    user = input("Enter username: ").strip()
    password = getpass.getpass("Enter password: ")
    try:
        conn = mysql.connector.connect(
            host="localhost",
            user=user,
            password=password,
            database="OnlineRetailStore",
            autocommit=False
        )
        if conn.is_connected():
            print(f"✅ Connected as '{user}'\n")
            return conn
    except Error as e:
        print(f"❌ Connection Error: {e}")
    return None

# -------------------------
# 2) Utility helpers
# -------------------------
def safe_input_int(prompt):
    """Read integer input safely."""
    try:
        return int(input(prompt).strip())
    except Exception:
        return None

def print_error(e):
    """Print DB error compactly."""
    print("❌ Error:", e)

# -------------------------
# 3) Read / View helpers
# -------------------------
def show_tables(cursor):
    cursor.execute("SHOW TABLES;")
    rows = cursor.fetchall()
    print("\n📋 Tables:")
    for (t,) in rows:
        print(" -", t)

def view_users(cursor):
    cursor.execute("SELECT user_id, name, email, phone_no, city FROM Users;")
    rows = cursor.fetchall()
    print("\n👥 Users:")
    print(tabulate(rows, headers=["ID","Name","Email","Phone","City"], tablefmt="fancy_grid"))

def view_products(cursor):
    cursor.execute("SELECT product_id, name, category, price, stock FROM Products;")
    rows = cursor.fetchall()
    print("\n📦 Products:")
    print(tabulate(rows, headers=["ID","Name","Category","Price","Stock"], tablefmt="fancy_grid"))

def view_carts(cursor):
    cursor.execute("""
        SELECT c.cart_id, u.name, c.amount, c.updated_at
        FROM Cart c JOIN Users u ON c.user_id = u.user_id;
    """)
    rows = cursor.fetchall()
    print("\n🛒 Carts:")
    print(tabulate(rows, headers=["Cart ID","User","Amount","Updated At"], tablefmt="fancy_grid"))

def view_cart_items(cursor):
    """View items for a specific cart (detailed)."""
    cart_id = safe_input_int("Cart ID: ")
    if cart_id is None:
        print("❌ Invalid Cart ID.")
        return
    cursor.execute("""
        SELECT ci.product_id, p.name, ci.quantity, p.price, (ci.quantity * p.price) AS line_total
        FROM Cart_Item ci JOIN Products p ON ci.product_id = p.product_id
        WHERE ci.cart_id = %s;
    """, (cart_id,))
    rows = cursor.fetchall()
    print(f"\n🧾 Items in Cart {cart_id}:")
    if rows:
        print(tabulate(rows, headers=["Product ID","Name","Quantity","Unit Price","Line Total"], tablefmt="fancy_grid"))
    else:
        print("⚠ Cart is empty or does not exist.")

def view_orders(cursor):
    cursor.execute("""
        SELECT o.order_id, u.name, o.amount, o.order_status, o.order_date
        FROM Orders o JOIN Users u ON o.user_id = u.user_id
        ORDER BY o.order_date DESC LIMIT 50;
    """)
    rows = cursor.fetchall()
    print("\n🧾 Orders:")
    print(tabulate(rows, headers=["Order ID","User","Amount","Status","Date"], tablefmt="fancy_grid"))

def view_payments(cursor):
    cursor.execute("SELECT payment_id, order_id, amount, status, method, payment_date FROM Payment;")
    rows = cursor.fetchall()
    print("\n💳 Payments:")
    print(tabulate(rows, headers=["Payment ID","Order ID","Amount","Status","Method","Date"], tablefmt="fancy_grid"))

def view_tracking(cursor):
    cursor.execute("SELECT tracking_id, order_id, status, notes, updated_at FROM Tracking_History ORDER BY updated_at DESC;")
    rows = cursor.fetchall()
    print("\n🚚 Tracking History:")
    print(tabulate(rows, headers=["Tracking ID","Order ID","Status","Notes","Updated At"], tablefmt="fancy_grid"))

# -------------------------
# 4) Create / Insert helpers
# -------------------------
def add_user(cursor, conn):
    """Insert a new user record."""
    name = input("Name: ").strip()
    phone = input("Phone (10-15 digits): ").strip()
    email = input("Email: ").strip()
    street = input("Street: ").strip()
    city = input("City: ").strip()
    state = input("State: ").strip()
    try:
        cursor.execute("""
            INSERT INTO Users (name, phone_no, email, street, city, state)
            VALUES (%s, %s, %s, %s, %s, %s);
        """, (name, phone, email, street, city, state))
        conn.commit()
        # create a cart for this user automatically
        user_id = cursor.lastrowid
        cursor.execute("INSERT INTO Cart (user_id) VALUES (%s);", (user_id,))
        conn.commit()
        print("✅ User and cart created.")
    except Error as e:
        conn.rollback()
        print_error(e)

def add_product(cursor, conn):
    """Insert a new product."""
    name = input("Product Name: ").strip()
    desc = input("Description: ").strip()
    category = input("Category: ").strip()
    try:
        price = float(input("Price: ").strip())
        stock = int(input("Stock: ").strip())
    except ValueError:
        print("❌ Invalid numeric input.")
        return
    try:
        cursor.execute("""
            INSERT INTO Products (name, description, category, price, stock)
            VALUES (%s, %s, %s, %s, %s);
        """, (name, desc, category, price, stock))
        conn.commit()
        print("✅ Product added.")
    except Error as e:
        conn.rollback()
        print_error(e)

def add_item_to_cart(cursor, conn):
    """Add or update a Cart_Item; triggers will update Cart.amount."""
    try:
        cart_id = int(input("Cart ID: ").strip())
        product_id = int(input("Product ID: ").strip())
        quantity = int(input("Quantity: ").strip())
    except Exception:
        print("❌ Invalid numeric input.")
        return
    try:
        # if exists -> update quantity, else insert
        cursor.execute("SELECT quantity FROM Cart_Item WHERE cart_id=%s AND product_id=%s;", (cart_id, product_id))
        row = cursor.fetchone()
        if row:
            new_qty = row[0] + quantity
            cursor.execute("UPDATE Cart_Item SET quantity=%s WHERE cart_id=%s AND product_id=%s;", (new_qty, cart_id, product_id))
            print("🔁 Updated existing cart item quantity.")
        else:
            cursor.execute("INSERT INTO Cart_Item (cart_id, product_id, quantity) VALUES (%s, %s, %s);",
                           (cart_id, product_id, quantity))
            print("➕ Added new item to cart.")
        conn.commit()
        cursor.execute("SELECT amount FROM Cart WHERE cart_id = %s;", (cart_id,))
        amt = cursor.fetchone()[0]
        print(f"✅ Cart {cart_id} new amount: ₹{amt:.2f}")
    except Error as e:
        conn.rollback()
        print_error(e)

# -------------------------
# 5) Update / Delete helpers
# -------------------------
def update_cart_item(cursor, conn):
    """Update quantity for an item in cart."""
    try:
        cart_id = int(input("Cart ID: ").strip())
        product_id = int(input("Product ID: ").strip())
        quantity = int(input("New Quantity: ").strip())
    except Exception:
        print("❌ Invalid numeric input.")
        return
    try:
        cursor.execute("UPDATE Cart_Item SET quantity=%s WHERE cart_id=%s AND product_id=%s;", (quantity, cart_id, product_id))
        if cursor.rowcount == 0:
            print("⚠ No such item in cart.")
            conn.rollback()
            return
        conn.commit()
        cursor.execute("SELECT amount FROM Cart WHERE cart_id = %s;", (cart_id,))
        amt = cursor.fetchone()[0]
        print(f"✅ Cart {cart_id} updated. New amount: ₹{amt:.2f}")
    except Error as e:
        conn.rollback()
        print_error(e)

def remove_cart_item(cursor, conn):
    """Remove an item from a cart."""
    try:
        cart_id = int(input("Cart ID: ").strip())
        product_id = int(input("Product ID: ").strip())
    except Exception:
        print("❌ Invalid numeric input.")
        return
    try:
        cursor.execute("DELETE FROM Cart_Item WHERE cart_id=%s AND product_id=%s;", (cart_id, product_id))
        if cursor.rowcount == 0:
            print("⚠ No such item to delete.")
            conn.rollback()
            return
        conn.commit()
        cursor.execute("SELECT amount FROM Cart WHERE cart_id = %s;", (cart_id,))
        amt = cursor.fetchone()[0]
        print(f"🗑 Item removed. Cart {cart_id} amount now: ₹{amt:.2f}")
    except Error as e:
        conn.rollback()
        print_error(e)

def update_order_status(cursor, conn):
    """Update status of an order."""
    try:
        order_id = int(input("Order ID: ").strip())
    except Exception:
        print("❌ Invalid order id.")
        return
    new_status = input("New Status (Pending/Processing/Shipped/Delivered/Cancelled): ").strip()
    if new_status not in ('Pending','Processing','Shipped','Delivered','Cancelled'):
        print("❌ Invalid status.")
        return
    try:
        cursor.execute("UPDATE Orders SET order_status=%s WHERE order_id=%s;", (new_status, order_id))
        if cursor.rowcount == 0:
            print("⚠ No such order.")
            conn.rollback()
            return
        conn.commit()
        print("✅ Order status updated.")
    except Error as e:
        conn.rollback()
        print_error(e)

def delete_order(cursor, conn):
    """Delete an order (Order_Item cascades and triggers restore stock)."""
    try:
        order_id = int(input("Order ID to delete: ").strip())
    except Exception:
        print("❌ Invalid order id.")
        return
    try:
        cursor.execute("DELETE FROM Orders WHERE order_id = %s;", (order_id,))
        if cursor.rowcount == 0:
            print("⚠ No such order to delete.")
            conn.rollback()
            return
        conn.commit()
        print("🗑 Order deleted.")
    except Error as e:
        conn.rollback()
        print_error(e)

# -------------------------
# 6) Create Order workflow (option 10) - now full conversion from cart
# -------------------------
def create_order_from_cart(cursor, conn):
    """
    Create an order record from a user's cart and copy cart items to order items.
    This fires your Order_Item BEFORE/AFTER triggers to validate and decrement stock.
    """
    try:
        user_id = int(input("User ID: ").strip())
    except Exception:
        print("❌ Invalid user id.")
        return

    # fetch cart
    cursor.execute("SELECT cart_id, amount FROM Cart WHERE user_id = %s;", (user_id,))
    row = cursor.fetchone()
    if not row:
        print("⚠ No cart found for user (create one first).")
        return
    cart_id, amount = row

    details = input("Order details: ").strip()

    try:
        # Start transaction
        # 1) create Orders row
        cursor.execute("""
            INSERT INTO Orders (user_id, cart_id, amount, order_status, details)
            VALUES (%s, %s, %s, 'Pending', %s);
        """, (user_id, cart_id, amount, details))
        order_id = cursor.lastrowid

        # 2) fetch cart items to copy
        cursor.execute("""
            SELECT ci.product_id, ci.quantity, p.price
            FROM Cart_Item ci JOIN Products p ON ci.product_id = p.product_id
            WHERE ci.cart_id = %s;
        """, (cart_id,))
        cart_items = cursor.fetchall()

        if not cart_items:
            # nothing to copy: rollback and inform
            conn.rollback()
            print("⚠ Cart is empty. Order not created.")
            # delete the empty order we created
            cursor.execute("DELETE FROM Orders WHERE order_id=%s;", (order_id,))
            conn.commit()
            return

        # 3) Insert Order_Items (this will invoke BEFORE/AFTER triggers to check and decrement stock)
        for pid, qty, unit_price in cart_items:
            cursor.execute("""
                INSERT INTO Order_Item (order_id, product_id, quantity, price_at_purchase)
                VALUES (%s, %s, %s, %s);
            """, (order_id, pid, qty, unit_price))

        # 4) Commit all changes
        conn.commit()

        # 5) Clear cart items (optional) and update cart amount (triggers will recalc)
        cursor.execute("DELETE FROM Cart_Item WHERE cart_id = %s;", (cart_id,))
        conn.commit()
        cursor.execute("SELECT amount FROM Cart WHERE cart_id = %s;", (cart_id,))
        amt_after = cursor.fetchone()[0]
        print(f"✅ Order {order_id} created successfully. Cart {cart_id} cleared. Cart amount now ₹{amt_after:.2f}")

    except Error as e:
        conn.rollback()
        # if order exists, try to delete partial order to keep DB clean
        try:
            if 'order_id' in locals():
                cursor.execute("DELETE FROM Orders WHERE order_id = %s;", (order_id,))
                conn.commit()
        except Exception:
            pass
        print_error(e)

# -------------------------
# 7) Call stored procedure / function
# -------------------------
def call_sp_get_orders_by_user(cursor):
    try:
        uid = int(input("Enter User ID: ").strip())
    except Exception:
        print("❌ Invalid user id.")
        return
    try:
        cursor.callproc("sp_get_orders_by_user", [uid])
        for result in cursor.stored_results():
            rows = result.fetchall()
            if rows:
                print(tabulate(rows, headers=["Order ID","Amount","Status","Date"], tablefmt="fancy_grid"))
            else:
                print("⚠ No orders found for user.")
    except Error as e:
        print_error(e)

def call_fn_total_spent(cursor):
    try:
        uid = int(input("Enter User ID: ").strip())
    except Exception:
        print("❌ Invalid user id.")
        return
    try:
        cursor.execute("SELECT fn_total_spent(%s);", (uid,))
        total = cursor.fetchone()[0]
        print(f"💰 Total spent by user {uid}: ₹{total:.2f}")
    except Error as e:
        print_error(e)

# -------------------------
# 8) Example complex queries
# -------------------------
def nested_query_products_above_avg(cursor):
    cursor.execute("""
        SELECT product_id, name, category, price FROM Products
        WHERE price > (SELECT AVG(price) FROM Products);
    """)
    rows = cursor.fetchall()
    print("\n📈 Products priced above average:")
    if rows:
        print(tabulate(rows, headers=["ID","Name","Category","Price"], tablefmt="fancy_grid"))
    else:
        print("⚠ No products found.")

def join_query_order_summary(cursor):
    cursor.execute("""
        SELECT u.name AS user, o.order_id, p.name AS product, oi.quantity
        FROM Users u
        JOIN Orders o ON u.user_id = o.user_id
        JOIN Order_Item oi ON o.order_id = oi.order_id
        JOIN Products p ON oi.product_id = p.product_id
        ORDER BY o.order_id DESC LIMIT 20;
    """)
    rows = cursor.fetchall()
    print("\n🔗 Order Summary (join):")
    print(tabulate(rows, headers=["User","Order ID","Product","Quantity"], tablefmt="fancy_grid"))

def aggregate_query_products_by_category(cursor):
    cursor.execute("""
        SELECT category, COUNT(*) AS total_products, SUM(stock) AS total_stock
        FROM Products
        GROUP BY category;
    """)
    rows = cursor.fetchall()
    print("\n📊 Product Category Summary:")
    print(tabulate(rows, headers=["Category","Total Products","Total Stock"], tablefmt="fancy_grid"))

# -------------------------
# 9) Additional helpers
# -------------------------
def show_db_users(cursor):
    """Show DB user accounts (requires mysql.USER read privilege)."""
    try:
        cursor.execute("SELECT user, host FROM mysql.user WHERE user LIKE 'store_%' OR user='root';")
        rows = cursor.fetchall()
        print("\n🧑‍💻 Database Users:")
        print(tabulate(rows, headers=["User","Host"], tablefmt="fancy_grid"))
    except Error as e:
        print("⚠ Unable to list database users (insufficient privilege).")

# -------------------------
# 10) CLI Main loop
# -------------------------
def main():
    conn = connect_db()
    if not conn:
        return
    cursor = conn.cursor()

    while True:
        print("\n====== Online Retail Store Management CLI ======")
        print("1  Show Tables")
        print("2  View Users")
        print("3  View Products")
        print("4  View Carts")
        print("5  View Orders")
        print("6  View Payments")
        print("7  View Tracking History")
        print("8  Add User")
        print("9  Add Product")
        print("10 Create Order from Cart (full conversion)")
        print("11 Update Order Status")
        print("12 Delete Order")
        print("13 Call SP: Get Orders By User")
        print("14 Call FN: Total Spent By User")
        print("15 Nested Query (Products above avg price)")
        print("16 Join Query (Order summary)")
        print("17 Aggregate Query (Products by category)")
        print("18 Add Item to Cart")
        print("19 View Items in Cart")
        print("20 Update Cart Item Quantity")
        print("21 Remove Item from Cart")
        print("22 Show DB Users (if permitted)")
        print("23 Switch User (re-login)")
        print("0  Exit")
        print("===============================================")

        choice = input("Enter choice: ").strip()

        if choice == "1":
            show_tables(cursor)
        elif choice == "2":
            view_users(cursor)
        elif choice == "3":
            view_products(cursor)
        elif choice == "4":
            view_carts(cursor)
        elif choice == "5":
            view_orders(cursor)
        elif choice == "6":
            view_payments(cursor)
        elif choice == "7":
            view_tracking(cursor)
        elif choice == "8":
            add_user(cursor, conn)
        elif choice == "9":
            add_product(cursor, conn)
        elif choice == "10":
            create_order_from_cart(cursor, conn)
        elif choice == "11":
            update_order_status(cursor, conn)
        elif choice == "12":
            delete_order(cursor, conn)
        elif choice == "13":
            call_sp_get_orders_by_user(cursor)
        elif choice == "14":
            call_fn_total_spent(cursor)
        elif choice == "15":
            nested_query_products_above_avg(cursor)
        elif choice == "16":
            join_query_order_summary(cursor)
        elif choice == "17":
            aggregate_query_products_by_category(cursor)
        elif choice == "18":
            add_item_to_cart(cursor, conn)
        elif choice == "19":
            view_cart_items(cursor)
        elif choice == "20":
            update_cart_item(cursor, conn)
        elif choice == "21":
            remove_cart_item(cursor, conn)
        elif choice == "22":
            show_db_users(cursor)
        elif choice == "23":
            # switch user: close and re-run main to prompt login again
            cursor.close()
            conn.close()
            print("🔁 Switching user... Please login again.")
            return main()
        elif choice == "0":
            break
        else:
            print("❌ Invalid choice.")

    cursor.close()
    conn.close()
    print("🔒 Connection closed.")

if __name__ == "__main__":
    main()
