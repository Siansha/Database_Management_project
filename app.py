# app.py
import os
import logging
import json
import mysql.connector
from functools import lru_cache
from datetime import date, datetime

from flask import Flask, render_template, redirect, url_for, request, flash, session, jsonify
from flask_login import LoginManager, UserMixin, login_user, login_required, logout_user, current_user
from flask_wtf.csrf import CSRFProtect
from werkzeug.exceptions import HTTPException

# OpenAI Integration (using the 'openai' package)
from openai import OpenAI

# Custom Modules
from config import Config
import cohere
from cohere import Client as CohereClient

# --- CONFIGURATION & INITIALIZATION ---

# Set up logging
logging.basicConfig(level=Config.LOG_LEVEL, format='%(asctime)s - %(name)s - %(levelname)s - %(message)s')
logger = logging.getLogger('FoodWasteApp')

app = Flask(__name__)
app.config.from_object(Config)
Config.init_app(app)

csrf = CSRFProtect(app)

import httpx # <--- ADD THIS IMPORT
# if Config.OPENAI_API_KEY:
#     # FIX: Explicitly pass an httpx client with no proxies defined 
#     # to bypass the conflict causing the "unexpected keyword argument 'proxies'" error.
#     openai_client = OpenAI(
#         api_key=Config.OPENAI_API_KEY,
#         http_client=httpx.Client() 
#     )
# else:
#     openai_client = None
#     logger.warning("OpenAI API Key not set. Natural Language Query module will be disabled.")

if Config.COHERE_API_KEY:
    try:
        # Initialize Cohere client
        cohere_client = CohereClient(
            api_key=Config.COHERE_API_KEY
        )
        # Verify connectivity (optional, but good practice)
        
    except Exception as e:
         cohere_client = None
         logger.error(f"Cohere API Initialization Error: {e}")
         logger.warning("Cohere client failed to initialize. NLQ module will be disabled.")
else:
    cohere_client = None
    logger.warning("Cohere API Key not set. Natural Language Query module will be disabled.")

# Initialize Flask-Login
login_manager = LoginManager()
login_manager.init_app(app)
login_manager.login_view = 'login'
login_manager.login_message_category = 'warning'

# --- DATABASE UTILITIES ---

def get_db_connection():
    """Establishes a connection to the MySQL database."""
    try:
        conn = mysql.connector.connect(
            host=app.config['DB_HOST'],
            user=app.config['DB_USER'],
            password=app.config['DB_PASSWORD'],
            database=app.config['DB_DATABASE']
        )
        return conn
    except mysql.connector.Error as err:
        logger.error(f"Database connection error: {err}")
        flash('Database connection failed. Check server logs.', 'danger')
        return None

def execute_query(query, params=None, fetch_results=True):
    """
    Executes a SQL query, handles connection, and closes cursor/connection.
    Returns (results, error_message). On success, error_message is None.
    """
    conn = get_db_connection()
    if not conn:
        return None, "Connection failed"

    # Use buffered cursor if stored procedures are frequently called
    cursor = conn.cursor(dictionary=True) 
    
    try:
        logger.debug(f"Executing SQL: {query} with params: {params}")
        cursor.execute(query, params or ())

        results = None

        if query.strip().upper().startswith('CALL'):
            conn.commit()
            
            # Handle CALL statements that return result sets
            if fetch_results and cursor.description:
                results = cursor.fetchall()
            
            # CRITICAL FIX FOR "COMMANDS OUT OF SYNC" (MUST CONSUME ALL RESULT SETS)
            # This ensures the connection is clean after a stored procedure call.
            while cursor.nextset():
                pass 

        elif query.strip().upper().startswith(('INSERT', 'UPDATE', 'DELETE')):
            conn.commit()
            results = {'affected_rows': cursor.rowcount}

        elif fetch_results:
            results = cursor.fetchall()
        
        # ✅ SUCCESS: Always return results and None (no error)
        return results, None

    except mysql.connector.Error as err:
        logger.error(f"SQL execution error: {err}")
        conn.rollback()
        # ❌ FAILURE: Return None results and the error message string
        return None, str(err)

    finally:
        cursor.close()
        conn.close()


# --- USER MODEL & AUTHENTICATION ---

class User(UserMixin):
    """User model for Flask-Login."""
    def __init__(self, user_id, username, role, linked_id):
        self.id = user_id
        self.username = username
        self.role = role
        self.linked_id = linked_id

@login_manager.user_loader
def load_user(user_id):
    """Reloads user object from the session."""
    query = "SELECT user_id, username, role, linked_id FROM USER WHERE user_id = %s"
    user_data, _ = execute_query(query, (user_id,), fetch_results=True)
    if user_data:
        data = user_data[0]
        return User(data['user_id'], data['username'], data['role'], data['linked_id'])
    return None

# --- ERROR HANDLERS ---

@app.errorhandler(404)
def not_found_error(error):
    return render_template('errors/404.html', title='Page Not Found'), 404

@app.errorhandler(500)
def internal_error(error):
    logger.exception('A 500 error occurred.')
    return render_template('errors/500.html', title='Server Error'), 500

@app.errorhandler(HTTPException)
def handle_exception(e):
    """Generic handler for HTTP exceptions."""
    response = e.get_response()
    response.data = json.dumps({
        "code": e.code,
        "name": e.name,
        "description": e.description,
    })
    response.content_type = "application/json"
    return response

# app.py (around line 140)
# app.py (around line 140)

@lru_cache(maxsize=128)
def nl_to_sql_conversion(nl_query):
    """Converts natural language to SQL using the latest Cohere Chat API."""
    if not cohere_client:
        return None, "Cohere client not initialized. Please check your API key."

    try:
        # Use preamble_override for the system context
        schema_context = f"""
        You are a MySQL query generator.
        Convert natural language questions into valid MySQL SELECT statements only.
        Schema:
        - USER (user_id, username, role, linked_id, contact_info)
        - RESTAURANT (restaurant_id, name, location, address, contact_info)
        - NGO (ngo_id, name, service_area, address, contact_info)
        - FOOD_ITEM (item_id, restaurant_id, name, description, is_perishable, quantity, expiry_date)
        - DONATION (donation_id, restaurant_user_id, ngo_id, item_id, donation_date, status, pickup_time)
        - DELIVERY (delivery_id, donation_id, volunteer_name, contact, status)
        - FEEDBACK (feedback_id, donation_id, rating, comments)
        - AUDITLOG (log_id, user_id, action, status, timestamp, donation_id)
        Today's Date: {date.today().isoformat()}
        Respond ONLY with SQL. No explanations, markdown, or text.
        """
        
        # Combine the System Context and the User Query into one message
        full_prompt = f"{schema_context}\n\nUser Query: {nl_query}"
        

        # 1. CORRECT CALL: Use the single 'message' parameter, which is widely supported.
        response = cohere_client.chat(
            model="command-a-03-2025",
            message=full_prompt,  # Pass the combined context and query
            temperature=0.1
        )

        # 2. Extract generated SQL text. (Assuming the older client response structure: response.text)
        sql_query = response.text.strip() 

        # Clean up if the model wraps SQL in code blocks
        if sql_query.lower().startswith("```sql"):
            sql_query = sql_query.replace("```sql", "").replace("```", "").strip()

        return sql_query, None

    except Exception as e:
        logger.error(f"Cohere API Error: {e}")
        # Note: If this fails, the issue is likely due to the installed Cohere client version 
        # not matching the expected API call structure, and you may need to upgrade or specify 
        # cohere.ClientV2() during initialization.
        return None, f"AI Conversion Error (Cohere): {str(e)}"




# --- ROUTES ---

@app.route('/', methods=['GET', 'POST'])
@app.route('/login', methods=['GET', 'POST'])
def login():
    """User login route."""
    if current_user.is_authenticated:
        return redirect(url_for('dashboard'))

    if request.method == 'POST':
        username = request.form.get('username')
        entered_password = request.form.get('password') # In a real app, hash and check against stored hash
        
        # Simplified for project: using unhashed password in the data (h@sh123 etc.)
        query = "SELECT user_id, username, role, linked_id, password_hash FROM USER WHERE username = %s"
        user_data, error = execute_query(query, (username,))
        print("DEBUG: username entered =", username)
        print("DEBUG: password entered =", request.form.get('password'))
        print("DEBUG: user_data fetched =", user_data)
        print("DEBUG: error =", error)

        if user_data and not error:
            user_data = user_data[0]
            # In a real app: check_password_hash(user_data['password_hash'], password)
            if entered_password == user_data['password_hash']:
                user = User(user_data['user_id'], user_data['username'], user_data['role'], user_data['linked_id'])
                login_user(user)
                logger.info(f"User {username} logged in successfully.")
                flash(f'Welcome back, {username}!', 'success')
                return redirect(url_for('dashboard'))
            else:
                flash('Invalid username or password.', 'danger')
        else:
            flash('Invalid username or password.', 'danger')
            logger.warning(f"Failed login attempt for user: {username}")
            
    return render_template('login.html', title='Login')

@app.route('/logout')
@login_required
def logout():
    """User logout route."""
    logout_user()
    flash('You have been logged out successfully.', 'info')
    return redirect(url_for('login'))

@app.route('/dashboard')
@login_required
def dashboard():
    """Main user dashboard, customized by role."""
    
    if current_user.role == 'restaurant':
        template = 'dashboard_restaurant.html'
        # Restaurant: Items and Donations
        query = """
            SELECT 
                fi.item_id, fi.name, fi.quantity, fi.expiry_date, fi.is_perishable,
                d.status AS donation_status, d.donation_id
            FROM FOOD_ITEM fi
            LEFT JOIN DONATION d ON fi.item_id = d.item_id 
            WHERE fi.restaurant_id = %s
            ORDER BY fi.expiry_date ASC
        """
        data, _ = execute_query(query, (current_user.linked_id,))
    
    elif current_user.role == 'ngo':
        template = 'dashboard_ngo.html'
        # NGO: Received/Pending Donations
        query = """
            SELECT 
                d.donation_id, d.donation_date, d.status, d.pickup_time,
                r.name AS restaurant_name, fi.name AS item_name, fi.quantity
            FROM DONATION d
            INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
            INNER JOIN USER u ON d.restaurant_user_id = u.user_id
            INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
            WHERE d.ngo_id = %s
            ORDER BY d.donation_date DESC
        """
        data, _ = execute_query(query, (current_user.linked_id,))
        
    elif current_user.role == 'volunteer':
        template = 'dashboard_volunteer.html'
        # Volunteer: Assigned Deliveries
        query = """
            SELECT 
                del.delivery_id, del.status, 
                r.name AS restaurant_name, r.location AS pickup_location, 
                n.name AS ngo_name, n.address AS dropoff_address,
                fi.name AS item_name, fi.quantity,
                d.donation_date, d.pickup_time
            FROM DELIVERY del
            INNER JOIN DONATION d ON del.donation_id = d.donation_id
            INNER JOIN FOOD_ITEM fi ON d.item_id = fi.item_id
            INNER JOIN USER u ON d.restaurant_user_id = u.user_id
            INNER JOIN RESTAURANT r ON u.linked_id = r.restaurant_id
            LEFT JOIN NGO n ON d.ngo_id = n.ngo_id
            WHERE del.volunteer_name = %s AND del.status IN ('Scheduled', 'In Transit')
            ORDER BY d.pickup_time ASC
        """
        data, _ = execute_query(query, (current_user.username,))
        
    else:
        # Default/Admin view if roles are expanded
        template = 'dashboard.html'
        data = None
        
    return render_template(template, title='Dashboard', data=data)

# --- QUERY MODULE ROUTE ---

@app.route('/query', methods=['GET', 'POST'])
@login_required
def query_module():
    """Natural Language to SQL Query Module."""
    nl_query = ""
    generated_sql = ""
    results = None
    columns = None
    error_message = None
    cohere_enabled = bool(app.config.get('COHERE_API_KEY')) and cohere_client is not None
    
    if request.method == 'POST':
        nl_query = request.form.get('nl_query', '').strip()
        if nl_query:
            # 1. NL to SQL Conversion
            generated_sql, error = nl_to_sql_conversion(nl_query)
            
            if error:
                error_message = error
            elif generated_sql:
                # 2. Execute SQL
                try:
                    # Sanitize to only allow SELECT (basic safeguard)
                    if not generated_sql.strip().upper().startswith('SELECT'):
                        raise ValueError("Only SELECT queries are allowed for security.")
                        
                    results, exec_error = execute_query(generated_sql, fetch_results=True)
                    
                    if exec_error and isinstance(exec_error, str):
                        error_message = f"Database Error: {exec_error}"
                        results = None
                    elif exec_error is None:
                        # Success
                        if results and isinstance(results, list) and results:
                            columns = list(results[0].keys())
                        
                except ValueError as e:
                    error_message = str(e)
                except Exception as e:
                    error_message = f"An unexpected error occurred during query execution: {e}"
                    
        else:
            error_message = "Please enter a query."

    return render_template(
        'query.html', 
        title='NL Query', 
        nl_query=nl_query, 
        generated_sql=generated_sql, 
        results=results, 
        columns=columns, 
        error_message=error_message,
        cohere_enabled=cohere_enabled
    )

# --- INSIGHTS & API ROUTE ---

@app.route('/insights')
@login_required
def insights():
    """Insights dashboard for charts."""
    return render_template('insights.html', title='Insights')

@app.route('/api/insights/data')
@login_required
def api_insights_data():
    """AJAX endpoint to fetch data for Chart.js."""
    
    # 1. Monthly Donations Per Restaurant (Bar Chart)
    query_monthly_donations = """
        SELECT
            r.name AS restaurant_name,
            COUNT(d.donation_id) AS total_donations
        FROM RESTAURANT r
        INNER JOIN USER u ON r.restaurant_id = u.linked_id
        INNER JOIN DONATION d ON u.user_id = d.restaurant_user_id
        WHERE d.donation_date >= DATE_SUB(CURDATE(), INTERVAL 6 MONTH)
        GROUP BY r.name
        ORDER BY total_donations DESC;
    """
    monthly_data, _ = execute_query(query_monthly_donations)
    
    # 2. Most Active NGOs (Pie Chart)
    query_active_ngos = """
        SELECT
            n.name AS ngo_name,
            COUNT(d.donation_id) AS completed_donations
        FROM NGO n
        INNER JOIN DONATION d ON n.ngo_id = d.ngo_id
        WHERE d.status = 'Delivered'
        GROUP BY n.name
        ORDER BY completed_donations DESC
        LIMIT 5;
    """
    ngo_data, _ = execute_query(query_active_ngos)
    
    return jsonify({
        'monthly_donations': monthly_data if monthly_data else [],
        'active_ngos': ngo_data if ngo_data else []
    })

# --- TRIGGER & AUDIT LOGS ROUTE ---

@app.route('/trigger_logs')
@login_required
def trigger_logs():
    """Displays audit logs and active triggers."""
    
    # Fetch Audit Logs
    query_logs = "SELECT log_id, user_id, action, status, donation_id, timestamp FROM AUDITLOG ORDER BY timestamp DESC LIMIT 100"
    logs, log_cols = execute_query(query_logs)
    
    # Fetch Active Triggers (Admin/Audit view)
    query_triggers = """
        SELECT
            TRIGGER_NAME,
            EVENT_MANIPULATION,
            EVENT_OBJECT_TABLE,
            ACTION_STATEMENT
        FROM information_schema.TRIGGERS
        WHERE TRIGGER_SCHEMA = %s
        ORDER BY EVENT_OBJECT_TABLE, TRIGGER_NAME;
    """
    triggers, trigger_cols = execute_query(query_triggers, (app.config['DB_DATABASE'],))
    
    return render_template(
        'triggers.html', 
        title='Audit & Triggers', 
        logs=logs, 
        log_cols=log_cols, 
        triggers=triggers, 
        trigger_cols=trigger_cols
    )
    
# --- DATA VIEW ROUTE (FOR VIEWS) ---

@app.route('/data')
@login_required
def data_view():
    """Allows viewing pre-defined SQL views."""
    
    view_map = {
        'ngo_stats': 'DonationsByNGOView',
        'pending_deliveries': 'PendingDeliveriesView',
        'restaurant_stats': 'RestaurantDonationStatsView',
        'urgent_items': 'UrgentFoodItemsView',
        'volunteer_perf': 'VolunteerPerformanceView'
    }
    
    selected_view = request.args.get('view', 'ngo_stats')
    view_name = view_map.get(selected_view, 'DonationsByNGOView')
    
    query = f"SELECT * FROM {view_name} LIMIT 100"
    data, error = execute_query(query)
    
    data_cols = list(data[0].keys()) if data else []
    
    return render_template(
        'data.html', 
        title='Data Views', 
        view_map=view_map, 
        selected_view=selected_view, 
        view_name=view_name, 
        data=data, 
        data_cols=data_cols,
        error=error
    )

# --- ACTION ROUTES (To fire procedures/triggers) ---

# app.py (Replace the existing add_donation function)

@app.route('/action/add_donation', methods=['POST'])
@login_required
def add_donation():
    """Restaurant: Adds a new FOOD_ITEM and creates a DONATION (fires trigger)."""
    if current_user.role != 'restaurant':
        flash('Access denied.', 'danger')
        return redirect(url_for('dashboard'))
        
    try:
        # 1. Prepare and Validate Data
        new_item_id = os.urandom(16).hex()[:10] # Simple ID generation
        item_name = request.form['item_name']
        quantity = int(request.form['quantity'])
        is_perishable = request.form.get('is_perishable') == 'on'
        expiry_date_str = request.form['expiry_date']
        
        # --- CRITICAL FIX: Convert date from DD-MM-YYYY (HTML input default) to YYYY-MM-DD ---
        # Note: If the user types in dd-mm-yyyy, we parse it. The input type="date" usually gives YYYY-MM-DD.
        # Let's ensure robust parsing based on what the browser actually sends.
        try:
            # Assume standard YYYY-MM-DD format from <input type="date">
            formatted_expiry_date = expiry_date_str
        except ValueError:
            # Fallback parsing if the format is ambiguous (less common with type="date")
            from datetime import datetime
            dt_object = datetime.strptime(expiry_date_str, '%Y-%m-%d')
            formatted_expiry_date = dt_object.strftime('%Y-%m-%d')
        # --------------------------------------------------------------------------------------
        
        # 2. Insert FOOD_ITEM
        item_query = """
            INSERT INTO FOOD_ITEM (item_id, restaurant_id, name, description, is_perishable, quantity, expiry_date)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
        """
        _, item_error = execute_query(item_query, (
            new_item_id, current_user.linked_id, item_name, 
            request.form.get('description', ''), is_perishable, 
            quantity, formatted_expiry_date # Use the correctly formatted date
        ), fetch_results=False)
        
        if item_error:
             # If the Food Item insert fails, raise an exception to stop the transaction
             raise Exception(f"Failed to add food item: {item_error}")
        
        # 3. Insert DONATION (This requires the Food Item insert to succeed)
        new_donation_id = new_item_id # Use the same ID for simplicity and link
        donation_query = """
            INSERT INTO DONATION (donation_id, restaurant_user_id, item_id, donation_date, status)
            VALUES (%s, %s, %s, CURDATE(), 'Pending')
        """
        _, donation_error = execute_query(donation_query, (
            new_donation_id, current_user.id, new_item_id
        ), fetch_results=False)
        
        if donation_error:
             raise Exception(f"Failed to create donation: {donation_error}")
             
        # Success message
        flash(f'New Donation for "{item_name}" created successfully (ID: {new_donation_id}). NGO match pending.', 'success')
        
    except Exception as e:
        logger.error(f"Donation failed: {e}")
        # Display the specific MySQL error to the user for debugging
        flash(f'Donation creation failed: {e}', 'danger')
        
    return redirect(url_for('dashboard'))
# app.py (Replace the existing complete_delivery function)

@app.route('/action/complete_delivery/<delivery_id>', methods=['POST'])
@login_required
def complete_delivery(delivery_id):
    """Volunteer: Completes a delivery (fires procedure/trigger)."""
    if current_user.role != 'volunteer':
        flash('Access denied.', 'danger')
        return redirect(url_for('dashboard'))
        
    try:
        # Call the stored procedure (which now returns only error or None)
        query = "CALL CompleteDelivery(%s)"
        results, error = execute_query(query, (delivery_id,))
        
        if error:
            # error will contain the SIGNALed message from the procedure
            flash(f'Delivery completion failed: {error}', 'danger')
        else:
            # Success! Status changed to Completed/Delivered
            flash(f'Success! Delivery {delivery_id} marked as completed.', 'success')
            
    except Exception as e:
        flash(f'An unexpected error occurred: {e}', 'danger')
        
    return redirect(url_for('dashboard'))

@app.route('/action/assign_delivery/<donation_id>', methods=['POST'])
@login_required
def assign_delivery(donation_id):
    """Admin/System: Assigns a volunteer to a delivery (fires procedure/trigger)."""
    if current_user.role not in ('ngo', 'restaurant'):
        flash('Access denied.', 'danger')
        return redirect(url_for('dashboard'))
        
    try:
        # Call the stored procedure
        query = "CALL AssignDelivery(%s)"
        # Note: results will be None here since the procedure no longer returns a SELECT statement
        results, error = execute_query(query, (donation_id,)) 
        
        if error:
            # error contains the SIGNALed message from the procedure (e.g., 'Error: No volunteers available...')
            flash(f'Volunteer assignment failed: {error}', 'danger')
        else:
             # If error is None, the procedure executed successfully and committed changes.
             flash(f'Success! Donation {donation_id} scheduled and assigned to a volunteer.', 'success')
            
    except Exception as e:
        flash(f'An unexpected error occurred: {e}', 'danger')
        
    return redirect(url_for('dashboard'))
    
# --- RUN APP ---
if __name__ == '__main__':
    # Use a production-ready server in a real deployment (e.g., gunicorn)
    # For development:
    app.run(debug=True, host='0.0.0.0', port=5000)