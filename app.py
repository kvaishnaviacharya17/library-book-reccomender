
from flask import Flask, render_template
import psycopg2
from dotenv import load_dotenv
import os

app = Flask(__name__, template_folder="templates")
load_dotenv()


def get_db_connection():
    return psycopg2.connect(
        host=os.getenv("DB_HOST"),
        port=os.getenv("DB_PORT"),
        database=os.getenv("DB_NAME"),
        user=os.getenv("DB_USER"),
        password=os.getenv("DB_PASSWORD")
    )


@app.route("/")
def home():
    return "Library Book Recommendation System is running!"


@app.route("/books/<int:subject_id>")
def show_books(subject_id):

    conn = get_db_connection()
    cur = conn.cursor()

    cur.execute("""
        SELECT title, author, description
        FROM books
        WHERE subject_id = %s
        ORDER BY title;
    """, (subject_id,))

    books = cur.fetchall()

    cur.close()
    conn.close()

    return render_template("python_books.html", books=books)


if __name__ == "__main__":
    app.run(debug=True)
