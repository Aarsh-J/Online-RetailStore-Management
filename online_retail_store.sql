-- =========================
-- Online Retail Store SQL
-- Complete with all required queries
-- =========================

-- Drop and recreate DB for a clean run
DROP DATABASE IF EXISTS OnlineRetailStore;
CREATE DATABASE OnlineRetailStore;
USE OnlineRetailStore;

-- Disable FK checks while dropping objects (safe reset)
SET FOREIGN_KEY_CHECKS = 0;

-- Drop objects if they exist (defensive)
DROP TRIGGER IF EXISTS trg_cart_after_insert;
DROP TRIGGER IF EXISTS trg_cart_after_update;
DROP TRIGGER IF EXISTS trg_cart_after_delete;
DROP TRIGGER IF EXISTS trg_orderitem_before_insert;
DROP TRIGGER IF EXISTS trg_orderitem_after_insert;
DROP TRIGGER IF EXISTS trg_orderitem_after_delete;

DROP TABLE IF EXISTS Tracking_History;
DROP TABLE IF EXISTS Payment;
DROP TABLE IF EXISTS Order_Item;
DROP TABLE IF EXISTS Orders;
DROP TABLE IF EXISTS Cart_Item;
DROP TABLE IF EXISTS Cart;
DROP TABLE IF EXISTS Product_Supplier;
DROP TABLE IF EXISTS Supplier;
DROP TABLE IF EXISTS Products;
DROP TABLE IF EXISTS Users;

SET FOREIGN_KEY_CHECKS = 1;

-- -------------------------
-- Users table
-- -------------------------
CREATE TABLE Users (
    user_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    phone_no VARCHAR(15) NOT NULL UNIQUE,
    email VARCHAR(150) NOT NULL UNIQUE,
    street VARCHAR(255),
    city VARCHAR(100),
    state VARCHAR(100),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT chk_email_format CHECK (email LIKE '%_@__%.__%'),
    CONSTRAINT chk_phone_digits CHECK (phone_no REGEXP '^[0-9]{10,15}$')
) ENGINE=InnoDB;

CREATE INDEX idx_users_email ON Users(email);

-- -------------------------
-- Products table
-- -------------------------
CREATE TABLE Products (
    product_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    description TEXT,
    category VARCHAR(100),
    price DECIMAL(10,2) NOT NULL DEFAULT 0.00,
    stock INT NOT NULL DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT chk_price_nonneg CHECK (price >= 0),
    CONSTRAINT chk_stock_nonneg CHECK (stock >= 0),
    CONSTRAINT chk_name_len CHECK (LENGTH(name) >= 1)
) ENGINE=InnoDB;

CREATE INDEX idx_products_name ON Products(name);
CREATE INDEX idx_products_category ON Products(category);

-- -------------------------
-- Cart table (one cart per user)
-- -------------------------
CREATE TABLE Cart (
    cart_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL UNIQUE,
    amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_cart_user FOREIGN KEY (user_id) REFERENCES Users(user_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_cart_amount_nonneg CHECK (amount >= 0)
) ENGINE=InnoDB;

CREATE INDEX idx_cart_user ON Cart(user_id);

-- -------------------------
-- Cart_Item table
-- -------------------------
CREATE TABLE Cart_Item (
    cart_id INT NOT NULL,
    product_id INT NOT NULL,
    quantity INT NOT NULL DEFAULT 1,
    PRIMARY KEY (cart_id, product_id),
    CONSTRAINT fk_cartitem_cart FOREIGN KEY (cart_id) REFERENCES Cart(cart_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_cartitem_product FOREIGN KEY (product_id) REFERENCES Products(product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_cartitem_quantity CHECK (quantity > 0)
) ENGINE=InnoDB;

CREATE INDEX idx_cartitem_product ON Cart_Item(product_id);

-- -------------------------
-- Orders table
-- -------------------------
CREATE TABLE Orders (
    order_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    cart_id INT,
    amount DECIMAL(12,2) NOT NULL,
    order_status VARCHAR(30) NOT NULL DEFAULT 'Pending',
    order_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    details VARCHAR(255),
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_order_user FOREIGN KEY (user_id) REFERENCES Users(user_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_order_cart FOREIGN KEY (cart_id) REFERENCES Cart(cart_id)
        ON DELETE SET NULL ON UPDATE CASCADE,
    CONSTRAINT chk_order_amount_nonneg CHECK (amount >= 0),
    CONSTRAINT chk_order_status CHECK (order_status IN ('Pending','Processing','Shipped','Delivered','Cancelled'))
) ENGINE=InnoDB;

CREATE INDEX idx_orders_user ON Orders(user_id);
CREATE INDEX idx_orders_status ON Orders(order_status);

-- -------------------------
-- Order_Item table
-- -------------------------
CREATE TABLE Order_Item (
    order_item_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    product_id INT NOT NULL,
    quantity INT NOT NULL DEFAULT 1,
    price_at_purchase DECIMAL(10,2) NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_orderitem_order FOREIGN KEY (order_id) REFERENCES Orders(order_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT fk_orderitem_product FOREIGN KEY (product_id) REFERENCES Products(product_id)
        ON DELETE RESTRICT ON UPDATE CASCADE,
    CONSTRAINT chk_orderitem_quantity CHECK (quantity > 0),
    CONSTRAINT chk_price_at_purchase CHECK (price_at_purchase >= 0)
) ENGINE=InnoDB;

CREATE INDEX idx_orderitem_order ON Order_Item(order_id);
CREATE INDEX idx_orderitem_product ON Order_Item(product_id);

-- -------------------------
-- Payment table
-- -------------------------
CREATE TABLE Payment (
    payment_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    amount DECIMAL(12,2) NOT NULL,
    status VARCHAR(30) NOT NULL DEFAULT 'Pending',
    method VARCHAR(50),
    payment_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_payment_order FOREIGN KEY (order_id) REFERENCES Orders(order_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_payment_amount_nonneg CHECK (amount >= 0),
    CONSTRAINT chk_payment_status CHECK (status IN ('Pending','Completed','Failed','Refunded','Partially Paid'))
) ENGINE=InnoDB;

CREATE INDEX idx_payment_order ON Payment(order_id);

-- -------------------------
-- Tracking_History table
-- -------------------------
CREATE TABLE Tracking_History (
    tracking_id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    order_id INT NOT NULL,
    status VARCHAR(50) NOT NULL,
    notes VARCHAR(255),
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_tracking_order FOREIGN KEY (order_id) REFERENCES Orders(order_id)
        ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT chk_tracking_status CHECK (LENGTH(status) > 0)
) ENGINE=InnoDB;

CREATE INDEX idx_tracking_order ON Tracking_History(order_id);

-- =========================================================
-- TRIGGERS
-- - Keep Cart.amount up-to-date after insert/update/delete on Cart_Item
-- - On Order_Item insert: check stock and decrement; on delete: restore stock
-- =========================================================

-- 1) After INSERT on Cart_Item -> recompute Cart.amount
DROP TRIGGER IF EXISTS trg_cart_after_insert;
DELIMITER $$
CREATE TRIGGER trg_cart_after_insert
AFTER INSERT ON Cart_Item
FOR EACH ROW
BEGIN
    UPDATE Cart c
    SET c.amount = (
        SELECT IFNULL(SUM(ci.quantity * p.price), 0)
        FROM Cart_Item ci
        JOIN Products p ON ci.product_id = p.product_id
        WHERE ci.cart_id = NEW.cart_id
    ),
    c.updated_at = CURRENT_TIMESTAMP
    WHERE c.cart_id = NEW.cart_id;
END$$
DELIMITER ;

-- 2) After UPDATE on Cart_Item -> recompute Cart.amount
DROP TRIGGER IF EXISTS trg_cart_after_update;
DELIMITER $$
CREATE TRIGGER trg_cart_after_update
AFTER UPDATE ON Cart_Item
FOR EACH ROW
BEGIN
    UPDATE Cart c
    SET c.amount = (
        SELECT IFNULL(SUM(ci.quantity * p.price), 0)
        FROM Cart_Item ci
        JOIN Products p ON ci.product_id = p.product_id
        WHERE ci.cart_id = NEW.cart_id
    ),
    c.updated_at = CURRENT_TIMESTAMP
    WHERE c.cart_id = NEW.cart_id;
END$$
DELIMITER ;

-- 3) After DELETE on Cart_Item -> recompute Cart.amount
DROP TRIGGER IF EXISTS trg_cart_after_delete;
DELIMITER $$
CREATE TRIGGER trg_cart_after_delete
AFTER DELETE ON Cart_Item
FOR EACH ROW
BEGIN
    UPDATE Cart c
    SET c.amount = (
        SELECT IFNULL(SUM(ci.quantity * p.price), 0)
        FROM Cart_Item ci
        JOIN Products p ON ci.product_id = p.product_id
        WHERE ci.cart_id = OLD.cart_id
    ),
    c.updated_at = CURRENT_TIMESTAMP
    WHERE c.cart_id = OLD.cart_id;
END$$
DELIMITER ;

-- 4) BEFORE INSERT on Order_Item -> check stock
DROP TRIGGER IF EXISTS trg_orderitem_before_insert;
DELIMITER $$
CREATE TRIGGER trg_orderitem_before_insert
BEFORE INSERT ON Order_Item
FOR EACH ROW
BEGIN
    DECLARE avail INT;
    SELECT stock INTO avail FROM Products WHERE product_id = NEW.product_id FOR UPDATE;
    IF avail IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Product does not exist';
    END IF;
    IF avail < NEW.quantity THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Insufficient stock for product';
    END IF;
END$$
DELIMITER ;

-- 5) AFTER INSERT on Order_Item -> decrement stock
DROP TRIGGER IF EXISTS trg_orderitem_after_insert;
DELIMITER $$
CREATE TRIGGER trg_orderitem_after_insert
AFTER INSERT ON Order_Item
FOR EACH ROW
BEGIN
    UPDATE Products
    SET stock = stock - NEW.quantity,
        updated_at = CURRENT_TIMESTAMP
    WHERE product_id = NEW.product_id;
END$$
DELIMITER ;

-- 6) AFTER DELETE on Order_Item -> restore stock
DROP TRIGGER IF EXISTS trg_orderitem_after_delete;
DELIMITER $$
CREATE TRIGGER trg_orderitem_after_delete
AFTER DELETE ON Order_Item
FOR EACH ROW
BEGIN
    UPDATE Products
    SET stock = stock + OLD.quantity,
        updated_at = CURRENT_TIMESTAMP
    WHERE product_id = OLD.product_id;
END$$
DELIMITER ;

-- =========================================================
-- SAMPLE DATA INSERTS
-- =========================================================

-- Products (with stock)
INSERT INTO Products (name, description, category, price, stock) VALUES
('Laptop Pro', 'High-performance laptop', 'Electronics', 1200.00, 10),
('Wireless Mouse', 'Ergonomic wireless mouse', 'Electronics', 25.50, 200),
('The Great Gatsby', 'Classic novel by F. Scott Fitzgerald', 'Books', 15.75, 120),
('Yoga Mat', 'Eco-friendly non-slip yoga mat', 'Sports', 30.00, 80),
('Coffee Maker', '12-cup drip coffee maker', 'Home Appliances', 55.25, 50),
('Noise-Canceling Headphones', 'Bluetooth ANC headphones', 'Electronics', 129.99, 70);

-- Users
INSERT INTO Users (name, phone_no, email, street, city, state) VALUES
('Alice Johnson', '9876543210', 'alice.j@example.com', '123 Maple St', 'Maplewood', 'New Jersey'),
('Bob Smith', '8765432109', 'bob.smith@example.com', '456 Oak Ave', 'Oakville', 'California'),
('Charlie Brown', '7654321098', 'charlie.b@example.com', '789 Pine Ln', 'Pinecrest', 'Florida'),
('Diana Prince', '6543210987', 'diana.p@example.com', '101 Amazon Cir', 'Themyscira', 'Virginia'),
('Ethan Hunt', '5432109876', 'ethan.h@example.com', '21 Jump St', 'Mission City', 'New York');

-- Create one cart per user
INSERT INTO Cart (user_id) VALUES (1),(2),(3),(4),(5);

-- Cart_Items (these will update cart.amount via triggers)
INSERT INTO Cart_Item (cart_id, product_id, quantity) VALUES
(1, 1, 1),
(1, 2, 1),
(2, 3, 1),
(3, 4, 2),
(4, 5, 1),
(5, 6, 1);

-- Create Orders (amounts set explicitly for initial demo)
INSERT INTO Orders (user_id, cart_id, amount, order_status, details) VALUES
(1, 1, 1225.50, 'Pending', 'Standard shipping'),
(2, 2, 15.75, 'Pending', 'Gift wrapped'),
(3, 3, 60.00, 'Pending', 'Express delivery'),
(4, 4, 55.25, 'Pending', 'Leave at front door'),
(5, 5, 129.99, 'Pending', 'Standard shipping');

-- Order_Items (will check stock and decrement via triggers)
INSERT INTO Order_Item (order_id, product_id, quantity, price_at_purchase) VALUES
(1, 1, 1, 1200.00),
(1, 2, 1, 25.50),
(2, 3, 1, 15.75),
(3, 4, 2, 30.00),
(4, 5, 1, 55.25),
(5, 6, 1, 129.99);

-- Payments
INSERT INTO Payment (order_id, amount, status, method) VALUES
(1, 1225.50, 'Completed', 'Credit Card'),
(2, 15.75, 'Completed', 'PayPal'),
(3, 60.00, 'Pending', 'Debit Card'),
(4, 55.25, 'Completed', 'Credit Card'),
(5, 129.99, 'Completed', 'Credit Card');

-- Tracking updates
INSERT INTO Tracking_History (order_id, status, notes) VALUES
(1, 'Shipped', 'Left warehouse on 2025-09-10'),
(1, 'In Transit', 'Arriving to local hub'),
(2, 'Delivered', 'Delivered on 2025-09-10'),
(3, 'Processing', 'Awaiting carrier pickup'),
(4, 'Out for Delivery', 'Courier out for delivery');

-- =========================================================
-- STORED PROCEDURE & FUNCTION
-- =========================================================

-- Stored Procedure: list orders for a user
DELIMITER $$
DROP PROCEDURE IF EXISTS sp_get_orders_by_user;
CREATE PROCEDURE sp_get_orders_by_user(IN uid INT)
BEGIN
    SELECT o.order_id, o.amount, o.order_status, o.order_date
    FROM Orders o
    WHERE o.user_id = uid
    ORDER BY o.order_date DESC;
END$$
DELIMITER ;

-- Function: total spent by a user (Delivered/Processing/Shipped considered)
DELIMITER $$
DROP FUNCTION IF EXISTS fn_total_spent;
CREATE FUNCTION fn_total_spent(uid INT)
RETURNS DECIMAL(12,2)
DETERMINISTIC
BEGIN
    DECLARE total DECIMAL(12,2);
    SELECT IFNULL(SUM(amount), 0) INTO total
    FROM Orders
    WHERE user_id = uid AND order_status IN ('Delivered','Shipped','Processing');
    RETURN total;
END$$
DELIMITER ;

-- =========================================================
-- COMPLEX QUERIES DEMONSTRATION
-- =========================================================

-- =========================================================
-- 1. NESTED QUERY (Subquery)
-- Objective: List all products priced higher than the average product price
-- =========================================================
SELECT 
    product_id,
    name,
    category,
    price
FROM Products
WHERE price > (
    SELECT AVG(price)
    FROM Products
);

-- =========================================================
-- 2. JOIN QUERY (Multi-table Join)
-- Objective: Get order summary with user name, order details, and product information
-- Demonstrates: INNER JOIN across 4 tables
-- =========================================================
SELECT 
    u.name AS customer_name,
    o.order_id,
    o.order_status,
    o.order_date,
    p.name AS product_name,
    oi.quantity,
    oi.price_at_purchase,
    (oi.quantity * oi.price_at_purchase) AS line_total
FROM Users u
JOIN Orders o ON u.user_id = o.user_id
JOIN Order_Item oi ON o.order_id = oi.order_id
JOIN Products p ON oi.product_id = p.product_id
ORDER BY o.order_date DESC, o.order_id;

-- =========================================================
-- 3. AGGREGATE QUERY (GROUP BY with aggregate functions)
-- Objective: Summarize products by category with counts and totals
-- Demonstrates: GROUP BY, COUNT, SUM, AVG
-- =========================================================
SELECT 
    category,
    COUNT(*) AS total_products,
    SUM(stock) AS total_stock,
    AVG(price) AS average_price,
    MIN(price) AS min_price,
    MAX(price) AS max_price
FROM Products
GROUP BY category
ORDER BY total_products DESC;

-- =========================================================
-- ADDITIONAL USEFUL QUERIES
-- =========================================================

-- Query: Find users with pending orders
SELECT DISTINCT 
    u.user_id,
    u.name,
    u.email,
    COUNT(o.order_id) AS pending_orders
FROM Users u
JOIN Orders o ON u.user_id = o.user_id
WHERE o.order_status = 'Pending'
GROUP BY u.user_id, u.name, u.email;

-- Query: Product popularity (most ordered products)
SELECT 
    p.product_id,
    p.name,
    p.category,
    SUM(oi.quantity) AS total_sold,
    COUNT(DISTINCT oi.order_id) AS number_of_orders
FROM Products p
JOIN Order_Item oi ON p.product_id = oi.product_id
GROUP BY p.product_id, p.name, p.category
ORDER BY total_sold DESC;

-- Query: Revenue by payment method
SELECT 
    method,
    COUNT(*) AS transaction_count,
    SUM(amount) AS total_revenue,
    AVG(amount) AS average_transaction
FROM Payment
WHERE status = 'Completed'
GROUP BY method
ORDER BY total_revenue DESC;

-- =========================================================
-- SECTION: DATABASE USER CREATION & PRIVILEGE ASSIGNMENT
-- =========================================================

-- Reset root password (optional)
ALTER USER 'root'@'localhost' IDENTIFIED BY 'root123';

-- Admin User: Full access to the OnlineRetailStore DB
CREATE USER IF NOT EXISTS 'store_admin'@'localhost' IDENTIFIED BY 'admin123';
GRANT ALL PRIVILEGES ON OnlineRetailStore.* TO 'store_admin'@'localhost' WITH GRANT OPTION;

-- Viewer User: Read-only access (SELECT only)
CREATE USER IF NOT EXISTS 'store_viewer'@'localhost' IDENTIFIED BY 'viewer123';
GRANT SELECT ON OnlineRetailStore.* TO 'store_viewer'@'localhost';

-- Apply all privilege changes
FLUSH PRIVILEGES;

-- =========================================================
-- VERIFICATION QUERIES (for testing)
-- =========================================================
-- SHOW GRANTS FOR 'store_admin'@'localhost';
-- SHOW GRANTS FOR 'store_viewer'@'localhost';
-- SELECT user, host FROM mysql.user WHERE user LIKE 'store_%';
-- SHOW TRIGGERS;
-- SHOW PROCEDURE STATUS WHERE Db = 'OnlineRetailStore';
-- SHOW FUNCTION STATUS WHERE Db = 'OnlineRetailStore';

-- =========================================================
-- END OF SQL SCRIPT
-- =========================================================