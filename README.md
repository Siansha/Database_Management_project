# 🥗 Online Food Waste Reduction Platform

## 🌟 Project Summary
This application is a production-grade, full-stack web platform built using **Flask (Python)** and **MySQL** designed to efficiently coordinate the donation, tracking, and delivery of surplus food from restaurants to NGOs via volunteers. The system emphasizes data integrity, security, and the use of advanced database features (Triggers, Stored Procedures, Views).

The interface features a custom **pastel-themed UI** and incorporates an **AI-powered Natural Language Query module**.

## 🏗️ Architecture & Technology Stack

* **Backend:** Python 3.10+, Flask
* **Database:** MySQL (via `mysql.connector`)
* **Authentication:** Flask-Login (Role-Based Access Control: Restaurant, NGO, Volunteer)
* **Security:** Flask-WTF (CSRF protection), Parameterized Queries, Secure Environment Loading (`python-dotenv`)
* **AI Integration:** Cohere API (for Natural Language to SQL conversion)
* **Frontend:** HTML5, CSS3, Jinja Templating, Chart.js (for data visualization)

---

## 🚀 Key Features

| Feature | Technical Implementation |
| :--- | :--- |
| **Full Donation Lifecycle** | Track items from creation (`Pending`) through volunteer assignment (`Accepted`) to final drop-off (`Delivered`). |
| **Automated Assignment** | Stored Procedure (`AssignDelivery`) automatically links the least busy volunteer and the least busy, **user-linked NGO** to a new donation. |
| **Real-time Auditing** | `AUDITLOG` table is automatically populated by **Triggers** (e.g., `AfterInsertDonationTrigger`), ensuring an immutable log of all status changes. |
| **Natural Language Query (NLQ)** | Users can ask complex data questions in plain English. Queries are converted to secure SQL via the **Cohere API** and executed safely. |
| **Reporting & Insights** | Dedicated endpoints fetch aggregated data for charts (Chart.js) and display complex reports using **SQL Views** (`RestaurantDonationStatsView`, `PendingDeliveriesView`). |
| **Data Integrity** | `PreventFoodItemDeletion` trigger enforces business logic by preventing deletion of active items. |

---

## 💻 Setup and Installation

### Prerequisites

1.  Python 3.10+
2.  MySQL Server (with the `mini_project` database created)

### Steps

1.  **Clone the Repository:**
    ```bash
    git clone [YOUR_REPO_URL]
    cd MINI_PROJ
    ```

2.  **Database Setup:**
    * Execute **`review2.sql`** to create the schema and insert initial data.
    * Execute **`review3.sql`** to create the Triggers, Procedures, Views, and Functions.

3.  **Virtual Environment:**
    ```bash
    python3 -m venv venv
    source venv/bin/activate  # macOS/Linux
    .\venv\Scripts\Activate.ps1 # Windows PowerShell
    ```

4.  **Install Dependencies:**
    ```bash
    pip install -r requirements.txt
    ```

5.  **Configure Secrets:**
    * Create a file named **`.env`** in the project root.
    * Populate it with your credentials:
        ```env
        SECRET_KEY="A_VERY_LONG_RANDOM_STRING_FOR_FLASK_SECURITY"
        DB_HOST="localhost"
        DB_USER="root"
        DB_PASSWORD="your_mysql_password"
        COHERE_API_KEY="[YOUR_COHERE_API_KEY_HERE]"
        ```

6.  **Run the Application:**
    ```bash
    python app.py
    ```
    The application will be available at `http://127.0.0.1:5000/`.

### Demo Credentials

| Role | Username | Password |
| :--- | :--- | :--- |
| **Restaurant** | `rest_chef` | `h@sh123` |
| **NGO** | `ngo_director` | `h@sh789` |
| **Volunteer** | `vol_a` | `h@sh202` |

---

## 📜 Database Objects

This project heavily utilizes the following MySQL objects defined in `review3.sql`:

* **Procedures:** `AssignDelivery`, `CompleteDelivery`, `GenerateRestaurantReport`
* **Views:** `RestaurantDonationStatsView`, `PendingDeliveriesView`, `DonationsByNGOView`
* **Triggers:** `AfterInsertDonationTrigger`, `AfterUpdateDeliveryStatus`, `PreventFoodItemDeletion`

---

## 👩‍💻 Developed By:
[Siansha and Sucheta]