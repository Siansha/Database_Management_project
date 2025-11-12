
-- ============================================================================
-- REVIEW3.SQL - Advanced Database Features
-- Food Waste Reduction Platform - MySQL 8.x
-- ============================================================================
-- This script extends review2.sql with production-ready views, stored procedures,
-- triggers, and functions for the online food waste reduction platform.
-- 
-- Prerequisites: review2.sql must be executed first
-- Database: mini_project
-- ============================================================================

USE mini_project;

-- ============================================================================
-- SECTION 1: VIEWS
-- ============================================================================

-- View 1: Donations By NGO
-- Purpose: Shows all donations received by each NGO with aggregated details
DROP VIEW IF EXISTS DonationsByNGOView;

CREATE VIEW DonationsByNGOView AS
SELECT 
    n.ngo_id,
    n.name AS ngo_name,
    n.service_area,
    COUNT(d.donation_id) AS total_donations,
    SUM(CASE WHEN d.status = 'Delivered' THEN 1 ELSE 0 END) AS completed_donations,
    SUM(CASE WHEN d.status = 'Pending' THEN 1 ELSE 0 END) AS pending_donations,
    SUM(fi.quantity) AS total_food_quantity,
    GROUP_CONCAT(DISTINCT fi.name SEPARATOR ', ') AS food_items_received
FROM NGO n
LEFT JOIN DONATION d ON n.ngo_id = d.ngo_id
LEFT JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
GROUP BY n.ngo_id, n.name, n.service_area
ORDER BY completed_donations DESC;

-- View 2: Pending Deliveries
-- Purpose: Shows all deliveries with status 'Scheduled' or 'In Transit'
DROP VIEW IF EXISTS PendingDeliveriesView;

CREATE VIEW PendingDeliveriesView AS
SELECT 
    del.delivery_id,
    del.donation_id,
    don.donation_date,
    don.pickup_time,
    r.name AS restaurant_name,
    r.location AS restaurant_location,
    n.name AS ngo_name,
    n.address AS ngo_address,
    fi.name AS food_item,
    fi.quantity,
    fi.expiry_date,
    del.volunteer_name,
    del.contact AS volunteer_contact,
    del.status AS delivery_status,
    DATEDIFF(fi.expiry_date, CURDATE()) AS days_until_expiry
FROM DELIVERY del
INNER JOIN DONATION don ON del.donation_id = don.donation_id
INNER JOIN FOOD_ITEM fi ON don.item_id = fi.item_id
INNER JOIN USER u ON don.restaurant_user_id = u.user_id
INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
INNER JOIN NGO n ON don.ngo_id = n.ngo_id
WHERE del.status IN ('Scheduled', 'In Transit')
ORDER BY fi.expiry_date ASC, don.pickup_time ASC;

-- View 3: Restaurant Donation Statistics
-- Purpose: Provides donation metrics for each restaurant
DROP VIEW IF EXISTS RestaurantDonationStatsView;

CREATE VIEW RestaurantDonationStatsView AS
SELECT 
    r.restaurant_id,
    r.name AS restaurant_name,
    r.location,
    COUNT(DISTINCT d.donation_id) AS total_donations,
    SUM(fi.quantity) AS total_quantity_donated,
    AVG(f.rating) AS average_rating,
    SUM(CASE WHEN d.status = 'Delivered' THEN 1 ELSE 0 END) AS successful_donations,
    SUM(CASE WHEN d.status = 'Rejected' THEN 1 ELSE 0 END) AS rejected_donations,
    MAX(d.donation_date) AS last_donation_date
FROM RESTAURANT r
LEFT JOIN USER u ON r.restaurant_id = u.linked_id AND u.role = 'restaurant'
LEFT JOIN DONATION d ON u.user_id = d.restaurant_user_id
LEFT JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
LEFT JOIN FEEDBACK f ON d.donation_id = f.donation_id
GROUP BY r.restaurant_id, r.name, r.location
ORDER BY total_donations DESC;

-- View 4: Active Food Items Requiring Urgent Pickup
-- Purpose: Lists perishable items expiring soon that need immediate attention
DROP VIEW IF EXISTS UrgentFoodItemsView;

CREATE VIEW UrgentFoodItemsView AS
SELECT 
    fi.item_id,
    fi.name AS food_name,
    fi.quantity,
    fi.expiry_date,
    DATEDIFF(fi.expiry_date, CURDATE()) AS days_remaining,
    r.name AS restaurant_name,
    r.location,
    r.contact_info,
    COALESCE(d.status, 'Not Donated') AS donation_status
FROM FOOD_ITEM fi
INNER JOIN RESTAURANT r ON fi.restaurant_id = r.restaurant_id
LEFT JOIN DONATION d ON fi.item_id = d.item_id
WHERE fi.is_perishable = TRUE 
    AND fi.expiry_date >= CURDATE()
    AND DATEDIFF(fi.expiry_date, CURDATE()) <= 2
    AND (d.status IS NULL OR d.status IN ('Pending', 'Accepted'))
ORDER BY days_remaining ASC, fi.quantity DESC;

-- View 5: Volunteer Performance Metrics
-- Purpose: Tracks volunteer delivery performance
DROP VIEW IF EXISTS VolunteerPerformanceView;

CREATE VIEW VolunteerPerformanceView AS
SELECT 
    del.volunteer_name,
    del.contact,
    COUNT(del.delivery_id) AS total_deliveries,
    SUM(CASE WHEN del.status = 'Completed' THEN 1 ELSE 0 END) AS completed_deliveries,
    SUM(CASE WHEN del.status = 'In Transit' THEN 1 ELSE 0 END) AS ongoing_deliveries,
    AVG(f.rating) AS average_rating_received,
    COUNT(DISTINCT don.ngo_id) AS ngos_served
FROM DELIVERY del
LEFT JOIN DONATION don ON del.donation_id = don.donation_id
LEFT JOIN FEEDBACK f ON don.donation_id = f.donation_id
WHERE del.volunteer_name IS NOT NULL
GROUP BY del.volunteer_name, del.contact
ORDER BY completed_deliveries DESC;

-- ============================================================================
-- SECTION 2: STORED PROCEDURES
-- ============================================================================

-- Procedure 1: Assign Delivery to Available Volunteer
-- Purpose: Automatically assigns a volunteer to a donation based on availability
DROP PROCEDURE IF EXISTS AssignDelivery;

DELIMITER //

CREATE PROCEDURE AssignDelivery(
    IN p_donation_id VARCHAR(50)
)
BEGIN
    DECLARE v_volunteer_name VARCHAR(100);
    DECLARE v_volunteer_contact VARCHAR(100);
    DECLARE v_delivery_id VARCHAR(50);
    DECLARE v_donation_status VARCHAR(50);
    DECLARE v_existing_delivery INT;
    
    -- Check if donation exists and get its status
    SELECT status INTO v_donation_status
    FROM DONATION
    WHERE donation_id = p_donation_id;
    
    IF v_donation_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Donation ID does not exist.';
    END IF;
    
    IF v_donation_status NOT IN ('Accepted', 'Pending') THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Donation must be in Accepted or Pending status.';
    END IF;
    
    -- Check if delivery already exists
    SELECT COUNT(*) INTO v_existing_delivery
    FROM DELIVERY
    WHERE donation_id = p_donation_id;
    
    IF v_existing_delivery > 0 THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Delivery already assigned to this donation.';
    END IF;
    
    -- Find an available volunteer (simplified: least busy volunteer)
    SELECT u.username, u.contact_info
    INTO v_volunteer_name, v_volunteer_contact
    FROM USER u
    LEFT JOIN DELIVERY del ON u.username = del.volunteer_name AND del.status != 'Completed'
    WHERE u.role = 'volunteer'
    GROUP BY u.user_id, u.username, u.contact_info
    ORDER BY COUNT(del.delivery_id) ASC
    LIMIT 1;
    
    IF v_volunteer_name IS NULL THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: No volunteers available for assignment.';
    END IF;
    
    -- Generate delivery ID
    SET v_delivery_id = CONCAT('DEL-', p_donation_id);
    
    -- Create delivery record
    INSERT INTO DELIVERY (delivery_id, donation_id, volunteer_name, contact, status)
    VALUES (v_delivery_id, p_donation_id, v_volunteer_name, v_volunteer_contact, 'Scheduled');
    
    -- Update donation status if needed
    UPDATE DONATION
    SET status = 'Accepted'
    WHERE donation_id = p_donation_id AND status = 'Pending';
    
    -- Log the assignment
    INSERT INTO AUDITLOG (user_id, action, status, donation_id)
    VALUES (NULL, CONCAT('Delivery assigned to volunteer: ', v_volunteer_name), 'Scheduled', p_donation_id);
    
    SELECT CONCAT('Success: Delivery ', v_delivery_id, ' assigned to volunteer ', v_volunteer_name) AS Message;
END //

DELIMITER ;

-- Procedure 2: Match Donation With NGO Based on Preferences
-- Purpose: Suggests matching NGOs for a donation based on their preferences
DROP PROCEDURE IF EXISTS MatchDonationWithNGO;

DELIMITER //

CREATE PROCEDURE MatchDonationWithNGO(
    IN p_donation_id VARCHAR(50)
)
BEGIN
    DECLARE v_item_id VARCHAR(50);
    DECLARE v_is_perishable BOOLEAN;
    DECLARE v_restaurant_location VARCHAR(255);
    
    -- Get donation and food item details
    SELECT d.item_id, fi.is_perishable, r.location
    INTO v_item_id, v_is_perishable, v_restaurant_location
    FROM DONATION d
    INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
    INNER JOIN USER u ON d.restaurant_user_id = u.user_id
    INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
    WHERE d.donation_id = p_donation_id;
    
    IF v_item_id IS NULL THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Donation ID does not exist or has invalid data.';
    END IF;
    
    -- Find matching NGOs based on preferences
    SELECT 
        n.ngo_id,
        n.name AS ngo_name,
        n.service_area,
        n.contact_info,
        np.accepts_perishable,
        np.preferred_food_types,
        np.max_distance_km,
        CASE 
            WHEN v_is_perishable = FALSE OR np.accepts_perishable = TRUE THEN 'Match'
            ELSE 'No Match'
        END AS perishable_compatibility,
        'Check manually' AS distance_note
    FROM NGO n
    INNER JOIN NGO_PREFERENCE np ON n.ngo_id = np.ngo_id
    WHERE (v_is_perishable = FALSE OR np.accepts_perishable = TRUE)
        AND FIND_IN_SET(v_restaurant_location, n.service_area) > 0
    ORDER BY np.max_distance_km DESC
    LIMIT 10;
    
END //

DELIMITER ;

-- Procedure 3: Complete Delivery Process
-- Purpose: Updates delivery status to completed and logs the action
DROP PROCEDURE IF EXISTS CompleteDelivery;

DELIMITER //

CREATE PROCEDURE CompleteDelivery(
    IN p_delivery_id VARCHAR(50)
)
BEGIN
    DECLARE v_donation_id VARCHAR(50);
    DECLARE v_current_status VARCHAR(50);
    
    -- Get current delivery status
    SELECT donation_id, status 
    INTO v_donation_id, v_current_status
    FROM DELIVERY
    WHERE delivery_id = p_delivery_id;
    
    IF v_current_status IS NULL THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Delivery ID does not exist.';
    END IF;
    
    IF v_current_status = 'Completed' THEN
        SIGNAL SQLSTATE '45000' 
        SET MESSAGE_TEXT = 'Error: Delivery already marked as completed.';
    END IF;
    
    -- Update delivery status
    UPDATE DELIVERY
    SET status = 'Completed'
    WHERE delivery_id = p_delivery_id;
    
    -- Update donation status
    UPDATE DONATION
    SET status = 'Delivered'
    WHERE donation_id = v_donation_id;
    
    -- Log the completion
    INSERT INTO AUDITLOG (user_id, action, status, donation_id)
    VALUES (NULL, 'Delivery completed successfully', 'Delivered', v_donation_id);
    
    SELECT CONCAT('Success: Delivery ', p_delivery_id, ' marked as completed. Donation ', v_donation_id, ' delivered.') AS Message;
END //

DELIMITER ;

-- Procedure 4: Generate Donation Report for Restaurant
-- Purpose: Provides a comprehensive donation report for a specific restaurant
DROP PROCEDURE IF EXISTS GenerateRestaurantReport;

DELIMITER //

CREATE PROCEDURE GenerateRestaurantReport(
    IN p_restaurant_id VARCHAR(50),
    IN p_start_date DATE,
    IN p_end_date DATE
)
BEGIN
    -- Summary statistics
    SELECT 
        r.name AS restaurant_name,
        COUNT(DISTINCT d.donation_id) AS total_donations,
        SUM(fi.quantity) AS total_quantity,
        AVG(f.rating) AS average_rating,
        SUM(CASE WHEN d.status = 'Delivered' THEN fi.quantity ELSE 0 END) AS delivered_quantity,
        SUM(CASE WHEN d.status = 'Rejected' THEN fi.quantity ELSE 0 END) AS rejected_quantity
    FROM RESTAURANT r
    LEFT JOIN USER u ON r.restaurant_id = u.linked_id
    LEFT JOIN DONATION d ON u.user_id = d.restaurant_user_id 
        AND d.donation_date BETWEEN p_start_date AND p_end_date
    LEFT JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
    LEFT JOIN FEEDBACK f ON d.donation_id = f.donation_id
    WHERE r.restaurant_id = p_restaurant_id
    GROUP BY r.restaurant_id, r.name;
    
    -- Detailed donation list
    SELECT 
        d.donation_id,
        d.donation_date,
        fi.name AS food_item,
        fi.quantity,
        d.status,
        n.name AS ngo_name,
        f.rating,
        f.comments
    FROM DONATION d
    INNER JOIN USER u ON d.restaurant_user_id = u.user_id
    INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
    LEFT JOIN NGO n ON d.ngo_id = n.ngo_id
    LEFT JOIN FEEDBACK f ON d.donation_id = f.donation_id
    WHERE u.linked_id = p_restaurant_id
        AND d.donation_date BETWEEN p_start_date AND p_end_date
    ORDER BY d.donation_date DESC;
END //

DELIMITER ;

-- ============================================================================
-- SECTION 3: TRIGGERS
-- ============================================================================

-- Trigger 1: After Insert Donation - Log and Notify
-- Purpose: Logs new donations to audit table
DROP TRIGGER IF EXISTS AfterInsertDonationTrigger;

DELIMITER //

CREATE TRIGGER AfterInsertDonationTrigger
AFTER INSERT ON DONATION
FOR EACH ROW
BEGIN
    -- Log the new donation
    INSERT INTO AUDITLOG (user_id, action, status, donation_id)
    VALUES (
        NEW.restaurant_user_id,
        CONCAT('New donation created for item: ', NEW.item_id),
        NEW.status,
        NEW.donation_id
    );
END //

DELIMITER ;

-- Trigger 2: After Update Delivery Status
-- Purpose: Logs delivery status changes and updates donation accordingly
DROP TRIGGER IF EXISTS AfterUpdateDeliveryStatus;

DELIMITER //

CREATE TRIGGER AfterUpdateDeliveryStatus
AFTER UPDATE ON DELIVERY
FOR EACH ROW
BEGIN
    -- Only log if status actually changed
    IF OLD.status <> NEW.status THEN
        -- Log the status change
        INSERT INTO AUDITLOG (user_id, action, status, donation_id)
        VALUES (
            NULL,
            CONCAT('Delivery status updated from ', OLD.status, ' to ', NEW.status),
            NEW.status,
            NEW.donation_id
        );
        
        -- If delivery completed, update donation status
        IF NEW.status = 'Completed' THEN
            UPDATE DONATION
            SET status = 'Delivered'
            WHERE donation_id = NEW.donation_id;
        END IF;
    END IF;
END //

DELIMITER ;

-- Trigger 3: Before Delete Food Item - Prevent if Active Donation
-- Purpose: Prevents deletion of food items linked to active donations
DROP TRIGGER IF EXISTS PreventFoodItemDeletion;

DELIMITER //

CREATE TRIGGER PreventFoodItemDeletion
BEFORE DELETE ON FOOD_ITEM
FOR EACH ROW
BEGIN
    DECLARE active_count INT;
    
    SELECT COUNT(*) INTO active_count
    FROM DONATION
    WHERE item_id = OLD.item_id
        AND status IN ('Pending', 'Accepted');
    
    IF active_count > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Cannot delete food item: linked to active donation(s).';
    END IF;
END //

DELIMITER ;

-- Trigger 4: After Update Donation Status
-- Purpose: Logs donation status changes to audit table
DROP TRIGGER IF EXISTS AfterUpdateDonationStatus;

DELIMITER //

CREATE TRIGGER AfterUpdateDonationStatus
AFTER UPDATE ON DONATION
FOR EACH ROW
BEGIN
    IF OLD.status <> NEW.status THEN
        INSERT INTO AUDITLOG (user_id, action, status, donation_id)
        VALUES (
            NEW.restaurant_user_id,
            CONCAT('Donation status updated from ', OLD.status, ' to ', NEW.status),
            NEW.status,
            NEW.donation_id
        );
    END IF;
END //

DELIMITER ;

-- ============================================================================
-- SECTION 4: FUNCTIONS
-- ============================================================================

-- Function 1: Get NGO Priority Score
-- Purpose: Calculates priority score based on successful deliveries and ratings
DROP FUNCTION IF EXISTS GetNGOPriorityScore;

DELIMITER //

CREATE FUNCTION GetNGOPriorityScore(p_ngo_id VARCHAR(50))
RETURNS DECIMAL(5,2)
READS SQL DATA
BEGIN
    DECLARE v_score DECIMAL(5,2);
    DECLARE v_total_donations INT;
    DECLARE v_completed_donations INT;
    DECLARE v_avg_rating DECIMAL(3,2);
    
    -- Get donation statistics
    SELECT 
        COUNT(*) AS total,
        SUM(CASE WHEN status = 'Delivered' THEN 1 ELSE 0 END) AS completed
    INTO v_total_donations, v_completed_donations
    FROM DONATION
    WHERE ngo_id = p_ngo_id;
    
    -- Get average rating
    SELECT AVG(f.rating) INTO v_avg_rating
    FROM FEEDBACK f
    INNER JOIN DONATION d ON f.donation_id = d.donation_id
    WHERE d.ngo_id = p_ngo_id;
    
    -- Calculate score (weighted formula)
    -- Score = (completion_rate * 40) + (average_rating * 20) + (total_donations * 0.5)
    SET v_score = COALESCE(
        (v_completed_donations / NULLIF(v_total_donations, 0) * 40) +
        (COALESCE(v_avg_rating, 0) * 20) +
        (v_total_donations * 0.5),
        0
    );
    
    RETURN v_score;
END //

DELIMITER ;

-- Function 2: Get Available Delivery Count by Location
-- Purpose: Returns number of available volunteers in a specific location
DROP FUNCTION IF EXISTS GetAvailableVolunteerCount;

DELIMITER //

CREATE FUNCTION GetAvailableVolunteerCount(p_location VARCHAR(255))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT;
    
    -- Count volunteers not currently assigned to active deliveries
    SELECT COUNT(DISTINCT u.user_id) INTO v_count
    FROM USER u
    LEFT JOIN DELIVERY del ON u.username = del.volunteer_name 
        AND del.status IN ('Scheduled', 'In Transit')
    WHERE u.role = 'volunteer'
        AND del.delivery_id IS NULL;
    
    RETURN COALESCE(v_count, 0);
END //

DELIMITER ;

-- Function 3: Calculate Distance Compatibility
-- Purpose: Checks if donation is within NGO's service distance
DROP FUNCTION IF EXISTS IsDonationWithinDistance;

DELIMITER //

CREATE FUNCTION IsDonationWithinDistance(p_ngo_id VARCHAR(50), p_distance_km INT)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    DECLARE v_max_distance INT;
    
    SELECT max_distance_km INTO v_max_distance
    FROM NGO_PREFERENCE
    WHERE ngo_id = p_ngo_id;
    
    -- If no preference set, assume acceptable
    RETURN IF(v_max_distance IS NULL, TRUE, p_distance_km <= v_max_distance);
END //

DELIMITER ;

-- Function 4: Get Restaurant Donation Count in Period
-- Purpose: Returns total donations by a restaurant within a date range
DROP FUNCTION IF EXISTS GetRestaurantDonationCount;

DELIMITER //

CREATE FUNCTION GetRestaurantDonationCount(
    p_restaurant_id VARCHAR(50),
    p_days_back INT
)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_count INT;
    
    SELECT COUNT(*) INTO v_count
    FROM DONATION d
    INNER JOIN USER u ON d.restaurant_user_id = u.user_id
    WHERE u.linked_id = p_restaurant_id
        AND d.donation_date >= DATE_SUB(CURDATE(), INTERVAL p_days_back DAY);
    
    RETURN COALESCE(v_count, 0);
END //

DELIMITER ;

-- ============================================================================
-- SECTION 5: SAMPLE QUERIES
-- ============================================================================

-- Query 1: List all donations for a specific NGO
SELECT 
    d.donation_id,
    d.donation_date,
    r.name AS restaurant_name,
    fi.name AS food_item,
    fi.quantity,
    d.status,
    del.volunteer_name,
    f.rating,
    f.comments
FROM DONATION d
INNER JOIN NGO n ON d.ngo_id = n.ngo_id
INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
INNER JOIN USER u ON d.restaurant_user_id = u.user_id
INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
LEFT JOIN DELIVERY del ON d.donation_id = del.donation_id
LEFT JOIN FEEDBACK f ON d.donation_id = f.donation_id
WHERE n.ngo_id = 'n001'
ORDER BY d.donation_date DESC;

-- Query 2: Fetch delivery status and volunteer info for a donation
SELECT 
    d.donation_id,
    d.donation_date,
    d.status AS donation_status,
    del.delivery_id,
    del.status AS delivery_status,
    del.volunteer_name,
    del.contact AS volunteer_contact,
    r.name AS restaurant_name,
    n.name AS ngo_name,
    fi.name AS food_item
FROM DONATION d
LEFT JOIN DELIVERY del ON d.donation_id = del.donation_id
INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
INNER JOIN USER u ON d.restaurant_user_id = u.user_id
INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
LEFT JOIN NGO n ON d.ngo_id = n.ngo_id
WHERE d.donation_id = 'd001';

-- Query 3: Top 3 NGOs with most completed donations
SELECT 
    n.ngo_id,
    n.name,
    n.service_area,
    COUNT(d.donation_id) AS completed_donations,
    SUM(fi.quantity) AS total_food_quantity,
    AVG(f.rating) AS average_rating
FROM NGO n
INNER JOIN DONATION d ON n.ngo_id = d.ngo_id
INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
LEFT JOIN FEEDBACK f ON d.donation_id = f.donation_id
WHERE d.status = 'Delivered'
GROUP BY n.ngo_id, n.name, n.service_area
ORDER BY completed_donations DESC
LIMIT 3;

-- Query 4: Restaurants with highest donation frequency in past week
SELECT 
    r.restaurant_id,
    r.name,
    r.location,
    COUNT(d.donation_id) AS donations_this_week,
    SUM(fi.quantity) AS total_quantity,
    GROUP_CONCAT(DISTINCT fi.name SEPARATOR ', ') AS donated_items
FROM RESTAURANT r
INNER JOIN USER u ON r.restaurant_id = u.linked_id
INNER JOIN DONATION d ON u.user_id = d.restaurant_user_id
INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
WHERE d.donation_date >= DATE_SUB(CURDATE(), INTERVAL 7 DAY)
GROUP BY r.restaurant_id, r.name, r.location
ORDER BY donations_this_week DESC
LIMIT 5;

-- Query 5: All pending donations with expiry information
SELECT 
    d.donation_id,
    r.name AS restaurant_name,
    fi.name AS food_item,
    fi.quantity,
    fi.expiry_date,
    DATEDIFF(fi.expiry_date, CURDATE()) AS days_until_expiry,
    d.status,
    d.pickup_time
FROM DONATION d
INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
INNER JOIN USER u ON d.restaurant_user_id = u.user_id
INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
WHERE d.status IN ('Pending', 'Accepted')
    AND fi.expiry_date >= CURDATE()
ORDER BY days_until_expiry ASC;

-- Query 6: Volunteer workload analysis
SELECT 
    u.user_id,
    u.username AS volunteer_name,
    COUNT(del.delivery_id) AS total_assignments,
    SUM(CASE WHEN del.status = 'Completed' THEN 1 ELSE 0 END) AS completed,
    SUM(CASE WHEN del.status IN ('Scheduled', 'In Transit') THEN 1 ELSE 0 END) AS active
FROM USER u
LEFT JOIN DELIVERY del ON u.username = del.volunteer_name
WHERE u.role = 'volunteer'
GROUP BY u.user_id, u.username
ORDER BY total_assignments DESC;

-- Query 7: NGO preference matching for perishable items
SELECT 
    n.ngo_id,
    n.name,
    np.accepts_perishable,
    np.preferred_food_types,
    np.max_distance_km,
    COUNT(d.donation_id) AS total_received
FROM NGO n
INNER JOIN NGO_PREFERENCE np ON n.ngo_id = np.ngo_id
LEFT JOIN DONATION d ON n.ngo_id = d.ngo_id
WHERE np.accepts_perishable = TRUE
GROUP BY n.ngo_id, n.name, np.accepts_perishable, np.preferred_food_types, np.max_distance_km
ORDER BY total_received DESC;

-- Query 8: Audit log for specific donation lifecycle
SELECT 
    log_id,
    user_id,
    action,
    status,
    timestamp,
    donation_id
FROM AUDITLOG
WHERE donation_id = 'd001'
ORDER BY timestamp ASC;

-- ============================================================================
-- SECTION 6: UTILITY QUERIES FOR TESTING
-- ============================================================================

-- Test View: DonationsByNGOView
SELECT * FROM DonationsByNGOView LIMIT 5;

-- Test View: PendingDeliveriesView
SELECT * FROM PendingDeliveriesView;

-- Test View: RestaurantDonationStatsView
SELECT * FROM RestaurantDonationStatsView LIMIT 5;

-- Test Function: GetNGOPriorityScore
SELECT 
    ngo_id,
    name,
    GetNGOPriorityScore(ngo_id) AS priority_score
FROM NGO
ORDER BY priority_score DESC;

-- Test Function: GetAvailableVolunteerCount
SELECT GetAvailableVolunteerCount('KR Puram') AS available_volunteers;

-- Test Function: GetRestaurantDonationCount
SELECT 
    restaurant_id,
    name,
    GetRestaurantDonationCount(restaurant_id, 7) AS donations_last_7_days
FROM RESTAURANT
ORDER BY donations_last_7_days DESC;

-- ============================================================================
-- END OF REVIEW3.SQL
-- ============================================================================

-- NOTES FOR EXECUTION:
-- 1. Ensure review2.sql has been executed successfully before running this script
-- 2. All stored procedures can be called using: CALL ProcedureName(parameters);
-- 3. All functions can be used in SELECT statements
-- 4. Views are automatically updated when underlying tables change
-- 5. Triggers execute automatically on INSERT/UPDATE/DELETE operations

-- EXAMPLE PROCEDURE CALLS:
-- CALL AssignDelivery('d003');
-- CALL MatchDonationWithNGO('d006');
-- CALL CompleteDelivery('del03');
-- CALL GenerateRestaurantReport('r001', '2025-10-01', '2025-10-31');


-- create trigger to auto-update status

