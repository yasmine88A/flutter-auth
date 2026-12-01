
from pathlib import Path
from io import BytesIO
import hashlib
import re
import httpx
import chromadb
from pypdf import PdfReader

BASE_DIR = Path(__file__).resolve().parent

client = chromadb.PersistentClient(
    path=str(BASE_DIR / "chroma_data")
)

collection = client.get_or_create_collection(
    name="smart_documents",
    embedding_function=None
)


def embedding(text):
    response = httpx.post(
        "http://127.0.0.1:11434/api/embed",
        json={
            "model": "embeddinggemma",
            "input": text
        },
        timeout=120
    )

    response.raise_for_status()

    return response.json()["embeddings"][0]


def index_document(filename, content, scope="course"):
    extension = Path(filename).suffix.lower()

    if extension == ".pdf":
        reader = PdfReader(BytesIO(content))

        pages = [
            (i + 1, page.extract_text() or "")
            for i, page in enumerate(reader.pages)
        ]

    elif extension == ".txt":
        pages = [(1, content.decode("utf-8-sig"))]

    else:
        raise ValueError("Format non supporté.")

    document_id = hashlib.sha256(
        scope.encode() + filename.encode() + content
    ).hexdigest()

    count = 0

    for page_num, text in pages:
        text = re.sub(r"\s+", " ", text).strip()

        chunks = [
            text[i:i + 800]
            for i in range(0, len(text), 650)
            if text[i:i + 800].strip()
        ]

        for j, chunk in enumerate(chunks):
            collection.upsert(
                ids=[f"{document_id}_{page_num}_{j}"],
                documents=[chunk],
                embeddings=[embedding(chunk)],
                metadatas=[{
                    "source": filename,
                    "page": page_num,
                    "document_id": document_id,
                    "scope": scope
                }]
            )

            count += 1

    return document_id, count


if __name__ == "__main__":
    folder = BASE_DIR / "documents"
    folder.mkdir(exist_ok=True)

    for file in folder.iterdir():
        if file.is_file() and file.suffix.lower() in [
            ".pdf", ".txt"
        ]:
            document_id, count = index_document(
                file.name,
                file.read_bytes()
            )

            print(f"Indexation terminée : {file.name}")
            print(f"Passages indexés : {count}")

    print("Nombre total de passages :", collection.count())
