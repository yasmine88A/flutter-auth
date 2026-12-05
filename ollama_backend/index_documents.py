
from pathlib import Path
from io import BytesIO
import argparse
import base64
import hashlib
import json
import re

import httpx
import chromadb
from pypdf import PdfReader
import pymupdf

BASE_DIR = Path(__file__).resolve().parent
OLLAMA_BASE = "http://127.0.0.1:11434"
VISION_MODEL = "qwen3-vl:2b-instruct"

client = chromadb.PersistentClient(path=str(BASE_DIR / "chroma_data"))
collection = client.get_or_create_collection(
    name="smart_documents",
    embedding_function=None
)


def embedding(text):
    response = httpx.post(
        f"{OLLAMA_BASE}/api/embed",
        json={"model": "embeddinggemma", "input": text},
        timeout=120
    )
    response.raise_for_status()
    return response.json()["embeddings"][0]


def get_document_id(filename, content, scope):
    # Identifiant identique à celui de l'ancienne version.
    return hashlib.sha256(
        scope.encode() + filename.encode() + content
    ).hexdigest()


def index_document(filename, content, scope="course"):
    # API existante : l'import Flutter conserve le même comportement.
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

    document_id = get_document_id(filename, content, scope)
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
                    "scope": scope,
                    "kind": "text"
                }]
            )
            count += 1
    return document_id, count


# Sortie structurée : le modèle doit terminer un objet JSON court.
VISION_SCHEMA = {
    "type": "object",
    "properties": {
        "title": {"type": "string"},
        "facts": {
            "type": "array",
            "items": {"type": "string"},
            "minItems": 1,
            "maxItems": 12
        }
    },
    "required": ["title", "facts"],
    "additionalProperties": False
}

VISION_PROMPT = """Read the image of this PDF page. Return only a JSON object
with a title and a facts array. Write the facts in French.
Extract up to 12 distinct, short facts, especially exact numbers with their
labels, dates, main categories and their relationships in charts or diagrams.
One fact per item. Preserve units and qualifiers. Do not guess unreadable
information. Do not repeat any fact. Do not add prose outside the JSON."""


def parse_visual_description(content, done_reason):
    if not content.strip():
        raise ValueError("Description visuelle vide.")
    if done_reason == "length":
        raise ValueError("Sortie visuelle tronquee : aucune indexation de cette page.")
    try:
        obj = json.loads(content)
    except json.JSONDecodeError as exc:
        raise ValueError("Sortie visuelle JSON invalide.") from exc
    if not isinstance(obj, dict) or not isinstance(obj.get("title"), str):
        raise ValueError("Titre visuel absent ou invalide.")
    facts = obj.get("facts")
    if not isinstance(facts, list) or not 1 <= len(facts) <= 12:
        raise ValueError("Liste de faits visuels invalide.")
    clean = []
    seen = set()
    for fact in facts:
        if not isinstance(fact, str) or not fact.strip():
            raise ValueError("Fait visuel vide ou invalide.")
        fact = re.sub(r"\s+", " ", fact).strip()
        if len(fact) > 350:
            raise ValueError("Fait visuel anormalement long.")
        key = re.sub(r"[^\w]+", " ", fact.casefold()).strip()
        if not key or key in seen:
            raise ValueError("Repetition detectee dans les faits visuels.")
        seen.add(key)
        # Rejeter egalement les boucles de plusieurs mots dans un meme fait.
        words = key.split()
        for width in (3, 4, 5):
            grams = [tuple(words[i:i + width]) for i in range(len(words) - width + 1)]
            if grams and any(grams.count(g) >= 3 for g in set(grams)):
                raise ValueError("Boucle de repetition detectee dans un fait visuel.")
        clean.append(fact)
    title = obj["title"].strip()
    return "\n".join(([title] if title else []) + [f"- {fact}" for fact in clean])


def describe_page(page):
    # Rendu de la page complete, y compris les dessins vectoriels.
    scale = 1600 / max(page.rect.width, page.rect.height)
    pixmap = page.get_pixmap(
        matrix=pymupdf.Matrix(scale, scale),
        colorspace=pymupdf.csRGB,
        alpha=False
    )
    image_b64 = base64.b64encode(pixmap.tobytes("png")).decode("ascii")
    response = httpx.post(
        f"{OLLAMA_BASE}/api/chat",
        json={
            "model": VISION_MODEL,
            "messages": [{
                "role": "user",
                "content": VISION_PROMPT,
                "images": [image_b64]
            }],
            "format": VISION_SCHEMA,
            "stream": False,
            "options": {
                "temperature": 0.7,
                "top_p": 0.8,
                "top_k": 20,
                "repeat_penalty": 1.15,
                "repeat_last_n": 128,
                "num_ctx": 8192,
                "num_predict": 650
            },
            "keep_alive": "5m"
        },
        timeout=httpx.Timeout(600.0, connect=10.0)
    )
    response.raise_for_status()
    data = response.json()
    message = data.get("message", {})
    content = (message.get("content") or "").strip()
    print(
        f"Ollama : model={data.get('model')}, "
        f"done_reason={data.get('done_reason')}, "
        f"eval_count={data.get('eval_count')}, "
        f"content_chars={len(content)}",
        flush=True
    )
    try:
        return parse_visual_description(content, data.get("done_reason"))
    except ValueError:
        print("\nApercu de la sortie non indexee :\n" + content[:1600], flush=True)
        raise


def index_visual_pages(filename, content, scope="upload", page_numbers=None, force=False):
    """Indexe des descriptions visuelles, en complément des passages textuels.

    page_numbers=None : toutes les pages. Numérotation PDF à partir de 1.
    Les descriptions déjà stockées sont réutilisées, sauf avec force=True.
    """
    if Path(filename).suffix.lower() != ".pdf":
        raise ValueError("L'analyse visuelle attend un PDF.")
    document_id = get_document_id(filename, content, scope)
    count = 0
    with pymupdf.open(stream=content, filetype="pdf") as pdf:
        selected = (list(range(1, len(pdf) + 1)) if page_numbers is None
                    else list(dict.fromkeys(page_numbers)))
        if any(n < 1 or n > len(pdf) for n in selected):
            raise ValueError(f"Les pages doivent être comprises entre 1 et {len(pdf)}.")
        for n in selected:
            record_id = f"{document_id}_{n}_visual_v1"
            existing = collection.get(ids=[record_id], include=["documents"])
            if existing["ids"] and not force:
                print(f"\nPage {n} : description déjà indexée.", flush=True)
                print(existing["documents"][0], flush=True)
                count += 1
                continue
            print(f"\nAnalyse visuelle de la page {n}/{len(pdf)}...", flush=True)
            description = describe_page(pdf[n - 1])
            passage = f"Analyse visuelle de la page {n} (schémas, tableaux, infographies) :\n{description}"
            collection.upsert(
                ids=[record_id],
                documents=[passage],
                embeddings=[embedding(passage)],
                metadatas=[{
                    "source": filename,
                    "page": n,
                    "document_id": document_id,
                    "scope": scope,
                    "kind": "visual",
                    "vision_model": VISION_MODEL
                }]
            )
            count += 1
            print(description, flush=True)
            print(f"Page {n} : description enregistrée dans ChromaDB.", flush=True)
    return document_id, count


def main():
    parser = argparse.ArgumentParser(description="Indexation textuelle et visuelle locale")
    parser.add_argument("--visual", type=Path, help="PDF à analyser visuellement")
    parser.add_argument("--pages", type=int, nargs="+", help="Pages PDF à analyser (1-based)")
    parser.add_argument("--all-pages", action="store_true", help="Analyser toutes les pages")
    parser.add_argument("--scope", choices=["upload", "course"], default="upload")
    parser.add_argument("--force", action="store_true", help="Recalculer les descriptions existantes")
    args = parser.parse_args()
    if args.visual is not None:
        if bool(args.pages) == args.all_pages:
            parser.error("Choisir --pages ou --all-pages, mais pas les deux.")
        path = args.visual
        document_id, count = index_visual_pages(
            path.name, path.read_bytes(), args.scope,
            page_numbers=args.pages, force=args.force
        )
        print(f"\nDocument : {path.name}\nIdentifiant : {document_id}")
        print(f"Descriptions visuelles disponibles : {count}")
    else:
        if args.pages or args.all_pages or args.force:
            parser.error("Ces options nécessitent --visual.")
        folder = BASE_DIR / "documents"
        folder.mkdir(exist_ok=True)
        for file in folder.iterdir():
            if file.is_file() and file.suffix.lower() in [".pdf", ".txt"]:
                document_id, count = index_document(file.name, file.read_bytes())
                print(f"Indexation terminée : {file.name}")
                print(f"Passages indexés : {count}")
    print("Nombre total de passages :", collection.count())


if __name__ == "__main__":
    main()
