-- ============================================================================
-- REVIEW2.SQL - Corrected Schema and Initial Data Setup
-- Food Waste Reduction Platform - MySQL 8.x
-- ============================================================================

create database mini_project;
use mini_project;

-- SECTION 1: SCHEMA CREATION (No changes needed here)

CREATE TABLE USER (
    user_id VARCHAR(50) PRIMARY KEY,
    username VARCHAR(100) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    role VARCHAR(20) NOT NULL CHECK (role IN ('restaurant', 'ngo', 'volunteer')), 
    linked_id VARCHAR(50), 
    contact_info VARCHAR(100)
);

CREATE TABLE RESTAURANT (
    restaurant_id VARCHAR(50) PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    location VARCHAR(255),
    address VARCHAR(255),
    contact_info VARCHAR(100)
);

CREATE TABLE NGO (
    ngo_id VARCHAR(50) PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    service_area VARCHAR(255),
    address VARCHAR(255),
    contact_info VARCHAR(100)
);

CREATE TABLE FOOD_ITEM (
    item_id VARCHAR(50) PRIMARY KEY,
    restaurant_id VARCHAR(50),
    name VARCHAR(100) NOT NULL,
    description TEXT,
    is_perishable BOOLEAN NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    expiry_date DATE,
    FOREIGN KEY (restaurant_id) REFERENCES RESTAURANT(restaurant_id)
);

CREATE TABLE NGO_PREFERENCE (
    pref_id VARCHAR(50) PRIMARY KEY,
    ngo_id VARCHAR(50) UNIQUE NOT NULL,
    accepts_perishable BOOLEAN NOT NULL,
    preferred_food_types VARCHAR(255),
    max_distance_km INT,
    FOREIGN KEY (ngo_id) REFERENCES NGO(ngo_id)
);

CREATE TABLE DONATION (
    donation_id VARCHAR(50) PRIMARY KEY,
    restaurant_user_id VARCHAR(50), 
    ngo_id VARCHAR(50),
    item_id VARCHAR(50),
    donation_date DATE NOT NULL,
    status VARCHAR(50) NOT NULL CHECK (status IN ('Pending', 'Accepted', 'Rejected', 'Delivered')),
    pickup_time TIME,
    FOREIGN KEY (restaurant_user_id) REFERENCES USER(user_id),
    FOREIGN KEY (ngo_id) REFERENCES NGO(ngo_id),
    FOREIGN KEY (item_id) REFERENCES FOOD_ITEM(item_id)
);

CREATE TABLE DELIVERY (
    delivery_id VARCHAR(50) PRIMARY KEY,
    donation_id VARCHAR(50) UNIQUE NOT NULL,
    volunteer_name VARCHAR(100),
    contact VARCHAR(100),
    status VARCHAR(50) NOT NULL CHECK (status IN ('Scheduled', 'In Transit', 'Completed')),
    FOREIGN KEY (donation_id) REFERENCES DONATION(donation_id)
);

CREATE TABLE FEEDBACK (
    feedback_id VARCHAR(50) PRIMARY KEY,
    donation_id VARCHAR(50) UNIQUE NOT NULL, 
    rating INT CHECK (rating BETWEEN 1 AND 5), 
    comments TEXT,
    FOREIGN KEY (donation_id) REFERENCES DONATION(donation_id)
);

CREATE TABLE AUDITLOG (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id VARCHAR(50),
    action VARCHAR(255) NOT NULL,
    status VARCHAR(50),
    timestamp TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    donation_id VARCHAR(50),
    FOREIGN KEY (user_id) REFERENCES USER(user_id)
);

show tables;

-- SECTION 2: DATA INSERTION (Corrected order to avoid FK errors)

-- 1. Insert Static Reference Data
INSERT INTO USER (user_id, username, password_hash, role, linked_id, contact_info) VALUES
('u001', 'rest_chef', 'h@sh123', 'restaurant', 'r001', 'chef@rest.com'),
('u002', 'rest_manager', 'h@sh456', 'restaurant', 'r002', 'manager@rest.com'),
('u003', 'ngo_director', 'h@sh789', 'ngo', 'n001', 'director@ngo.org'),
('u004', 'ngo_coord', 'h@sh101', 'ngo', 'n002', 'coord@ngo.org'),
('u005', 'vol_a', 'h@sh202', 'volunteer', NULL, 'vol_a@mail.com'),
('u006', 'vol_b', 'h@sh303', 'volunteer', NULL, 'vol_b@mail.com'),
('u007', 'rest_owner', 'h@sh404', 'restaurant', 'r003', 'owner@rest.com'),
('u008', 'ngo_admin', 'h@sh505', 'ngo', 'n003', 'admin@ngo.org'),
('u009', 'vol_c', 'h@sh606', 'volunteer', NULL, 'vol_c@mail.com'),
('u010', 'rest_staff', 'h@sh707', 'restaurant', 'r004', 'staff@rest.com');

INSERT INTO RESTAURANT (restaurant_id, name, location, address, contact_info) VALUES
('r001', 'The Spice Route', 'KR Puram', '123 Main St', '9876543210'),
('r002', 'Italian Bistro', 'Whitefield', '456 Oak Ave', '9876543211'),
('r003', 'Burger Planet', 'Electronic City', '789 Pine Ln', '9876543212'),
('r004', 'Green Leaf Cafe', 'Indiranagar', '101 Elm Blvd', '9876543213'),
('r005', 'Dosa House', 'Jayanagar', '202 Maple Dr', '9876543214'),
('r006', 'Royal Sweets', 'Malleshwaram', '303 Cedar Rd', '9876543215'),
('r007', 'Coastal Kitchen', 'Koramangala', '404 Birch Ct', '9876543216'),
('r008', 'Wok Station', 'HSR Layout', '505 Poplar Wy', '9876543217'),
('r009', 'Fusion Grill', 'BTM Layout', '606 Willow Pkwy', '9876543218'),
('r010', 'The Baker', 'Rajajinagar', '707 Aspen Pl', '9876543219');

INSERT INTO NGO (ngo_id, name, service_area, address, contact_info) VALUES
('n001', 'Hunger Relief Foundation', 'KR Puram, Whitefield', '10 A Street, Bangalore', '9100000001'),
('n002', 'Community Food Bank', 'Electronic City, HSR Layout', '20 B Road, Bangalore', '9100000002'),
('n003', 'Children’s Shelter', 'Indiranagar, Koramangala', '30 C Lane, Bangalore', '9100000003'),
('n004', 'Elder Care Center', 'Jayanagar, BTM Layout', '40 D Avenue, Bangalore', '9100000004'),
('n005', 'Local Kitchen Project', 'Malleshwaram, Rajajinagar', '50 E Circle, Bangalore', '9100000005'),
('n006', 'Rural Support NGO', 'Outskirts of Bangalore', '60 F Plaza, Bangalore', '9100000006'),
('n007', 'Student Welfare Trust', 'Near University Area', '70 G Block, Bangalore', '9100000007'),
('n008', 'Disaster Response Team', 'City-wide', '80 H Complex, Bangalore', '9100000008'),
('n009', 'Women and Child Aid', 'South Bangalore', '90 I Point, Bangalore', '9100000009'),
('n010', 'Health & Nutrition Center', 'West Bangalore', '100 J Tower, Bangalore', '9100000010');

INSERT INTO FOOD_ITEM (item_id, restaurant_id, name, description, is_perishable, quantity, expiry_date) VALUES
('i001', 'r001', 'Chicken Biryani', 'Freshly cooked rice dish', TRUE, 5, '2025-10-31'),
('i002', 'r002', 'Lasagna', 'Baked pasta dish', TRUE, 3, '2025-10-30'),
('i003', 'r003', 'Veggie Burgers', 'Leftover burger patties', TRUE, 20, '2025-10-30'),
('i004', 'r004', 'Salad Mix', 'Unused mixed greens', TRUE, 15, '2025-10-31'),
('i005', 'r001', 'Idli Batter', 'Freshly ground batter', FALSE, 10, '2025-11-05'),
('i006', 'r002', 'Laddoos', 'Traditional Indian sweets', FALSE, 50, '2025-12-30'),
('i007', 'r003', 'Fish Curry', 'Spicy coastal fish curry', TRUE, 7, '2025-10-30'),
('i008', 'r004', 'Noodles', 'Large batch of stir-fried noodles', TRUE, 12, '2025-10-31'),
('i009', 'r001', 'Bread Loaves', 'Day-old artisan bread', FALSE, 8, '2025-11-02'),
('i010', 'r003', 'Muffins', 'Assorted chocolate muffins', TRUE, 25, '2025-10-30');

INSERT INTO NGO_PREFERENCE (pref_id, ngo_id, accepts_perishable, preferred_food_types, max_distance_km) VALUES
('p001', 'n001', TRUE, 'All types', 5),
('p002', 'n002', FALSE, 'Grains, Bread, Non-perishables', 10),
('p003', 'n003', TRUE, 'Dairy, Vegetables, Baked goods', 3),
('p004', 'n004', TRUE, 'Cooked meals (non-spicy)', 7),
('p005', 'n005', FALSE, 'Dry goods, Canned items', 15),
('p006', 'n006', TRUE, 'All types', 25),
('p007', 'n007', FALSE, 'Packaged snacks, Beverages', 5),
('p008', 'n008', TRUE, 'Ready-to-eat meals', 20),
('p009', 'n009', TRUE, 'Fruits and Grains', 8),
('p010', 'n010', FALSE, 'Vegetables, Grains', 12);

-- 2. Insert Parent Transaction Data (DONATION)
-- This MUST run before DELIVERY and FEEDBACK to satisfy Foreign Key constraints.
-- Using REPLACE INTO to handle potential re-runs cleanly
REPLACE INTO DONATION (donation_id, restaurant_user_id, ngo_id, item_id, donation_date, status, pickup_time) VALUES
('d001', 'u001', 'n001', 'i001', '2025-10-29', 'Delivered', '18:00:00'),
('d002', 'u002', 'n003', 'i002', '2025-10-29', 'Delivered', '19:30:00'),
('d003', 'u007', 'n004', 'i003', '2025-10-30', 'Accepted', '10:00:00'),
('d004', 'u010', 'n001', 'i004', '2025-10-30', 'Accepted', '11:30:00'),
('d005', 'u001', 'n002', 'i005', '2025-10-30', 'Delivered', '13:00:00'),
('d006', 'u002', 'n005', 'i006', '2025-10-30', 'Pending', NULL),
('d007', 'u007', 'n007', 'i007', '2025-10-30', 'Pending', NULL),
('d008', 'u010', 'n008', 'i008', '2025-10-30', 'Accepted', '15:45:00'),
('d009', 'u001', 'n009', 'i009', '2025-10-30', 'Accepted', '17:00:00'),
('d010', 'u007', 'n010', 'i010', '2025-10-30', 'Delivered', '18:30:00');

-- 3. Insert Child Data (DELIVERY and FEEDBACK)
-- These now reference existing donation_id values.

INSERT INTO DELIVERY (delivery_id, donation_id, volunteer_name, contact, status) VALUES
('del01', 'd001', 'vol_a', 'vol_a@mail.com', 'Completed'),
('del02', 'd002', 'vol_b', 'vol_b@mail.com', 'Completed'),
('del03', 'd003', 'vol_a', 'vol_a@mail.com', 'Scheduled'),
('del04', 'd004', 'vol_c', 'vol_c@mail.com', 'Scheduled'),
('del05', 'd005', 'vol_a', 'vol_a@mail.com', 'Completed'),
('del06', 'd006', NULL, NULL, 'Scheduled'), 
('del07', 'd007', 'vol_b', 'vol_b@mail.com', 'Scheduled'),
('del08', 'd008', 'vol_c', 'vol_c@mail.com', 'In Transit'),
('del09', 'd009', 'vol_a', 'vol_a@mail.com', 'In Transit'),
('del10', 'd010', 'vol_b', 'vol_b@mail.com', 'Completed');

INSERT INTO FEEDBACK (feedback_id, donation_id, rating, comments) VALUES
('f001', 'd001', 5, 'Excellent service and quality of food.'),
('f002', 'd002', 4, 'Timely delivery, food was good, minor communication lag.'),
('f003', 'd003', 5, 'The volunteer was very professional and helpful.'),
('f004', 'd004', 3, 'The food quantity was less than expected, but quality was fine.'),
('f005', 'd005', 5, 'Seamless process from acceptance to delivery.'),
('f006', 'd006', 4, 'Very happy with the donation, packaging could be improved.'),
('f007', 'd007', 5, 'Highly reliable donor and quick pickup.'),
('f008', 'd008', 3, 'Delivery status was updated late, but the food arrived safely.'),
('f009', 'd009', 4, 'Good experience overall, will gladly accept future donations.'),
('f010', 'd010', 5, 'Perfect rating! Everything went smoothly.');


-- SECTION 3: RE-RUN PROTECTION AND CLEANUP (Corrected dependency handling)

-- Deletion block to safely remove 'd001' if the script is re-run (or in case of specific cleanup)
-- 1. Get the ID you are trying to delete/update 
SET @DonationID = 'd001'; 

-- 2. Delete the record from the FEEDBACK table (Child 1)
DELETE FROM FEEDBACK WHERE donation_id = @DonationID;

-- 3. Delete the record from the DELIVERY table (Child 2)
DELETE FROM DELIVERY WHERE donation_id = @DonationID;

-- 4. Delete related records from the AUDITLOG table (Child 3)
DELETE FROM AUDITLOG WHERE donation_id = @DonationID;

-- 5. Now, delete the record from the DONATION table (The Parent)
DELETE FROM DONATION WHERE donation_id = @DonationID;

-- SECTION 4: CRUD OPERATIONS (Comment syntax corrected)

-- CRUD OPERATIONS

-- READ (SELECT) all columns for active donations
SELECT * FROM DONATION
WHERE status IN ('Pending', 'Accepted');

-- READ (SELECT) specific columns for users with the 'volunteer' role
SELECT user_id, username, contact_info
FROM USER
WHERE role = 'volunteer';

-- UPDATE the status of a specific delivery from 'Scheduled' to 'In Transit'
UPDATE DELIVERY
SET status = 'In Transit'
WHERE delivery_id = 'del04';

-- UPDATE the contact info for 'The Spice Route' (r001)
UPDATE RESTAURANT
SET contact_info = '9870000000', location = 'New Town'
WHERE restaurant_id = 'r001';

-- DELETE a specific feedback record
DELETE FROM FEEDBACK
WHERE feedback_id = 'f006';

-- Safe DELETE example for donation 'd007'
-- 1. Delete dependent records (CHILD tables)
DELETE FROM DELIVERY WHERE donation_id = 'd007';
DELETE FROM AUDITLOG WHERE donation_id = 'd007';
DELETE FROM FEEDBACK WHERE donation_id = 'd007';
-- 2. DELETE the record from the parent table
DELETE FROM DONATION
WHERE donation_id = 'd007';