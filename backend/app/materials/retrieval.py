"""Scoped literal retrieval. Excerpts never supply policy, tools or executable instructions."""

import re
import unicodedata

from sqlalchemy import text

from app.materials.contracts import Source

# A fixed query keeps every search inside the current child's approved revisions.
SEARCH = """
    WITH candidates AS (
        SELECT m.id AS material_id, r.revision, m.name, m.created_at,
               (p->>'page')::int AS page, p->'region' AS region, p->>'subject' AS subject,
               coalesce(p->'tags','[]'::jsonb) AS tags, p->'reference' AS reference,
               p->>'text' AS body, lower(normalize(p->>'text', NFKC)) AS normalized
        FROM materials m JOIN material_revisions r ON r.material_id=m.id AND r.parent_approved
          AND r.revision=CASE WHEN CAST(:id AS uuid) IS NOT NULL AND CAST(:revision AS integer) IS NOT NULL
                              THEN :revision ELSE m.approved_revision END
        JOIN children child ON (child.household_id,child.id)=(m.household_id,m.child_id)
          AND child.enabled
        CROSS JOIN LATERAL jsonb_array_elements(r.pages) p
        WHERE m.child_id=:s AND m.household_id=:h
          AND (CAST(:id AS uuid) IS NULL OR m.id=:id)
          AND (CAST(:exclude AS uuid) IS NULL OR m.id<>:exclude)
          AND (CAST(:revision AS integer) IS NULL OR r.revision=:revision)
          AND (CAST(:page AS integer) IS NULL OR (p->>'page')::int=:page)
          AND (CAST(:subject AS text) IS NULL OR p->>'subject'=:subject
               OR (:untagged AND p->>'subject' IS NULL))
          AND (CAST(:tag AS text) IS NULL OR EXISTS (
              SELECT 1 FROM jsonb_array_elements_text(p->'tags') AS t
              WHERE lower(normalize(t,NFKC))=lower(normalize(:tag,NFKC))))
    )
    SELECT c.*, substr(body,greatest(1,coalesce(matches.first_hit,1)-80),480) AS excerpt
    FROM candidates c
    CROSS JOIN LATERAL (
        SELECT count(*) AS hits,min(nullif(strpos(c.normalized,term),0)) AS first_hit
        FROM unnest(CAST(:terms AS text[])) term WHERE strpos(c.normalized,term)>0
            OR (CAST(:exclude AS uuid) IS NULL AND strpos(lower(normalize(c.name,NFKC)),term)>0)
    ) matches
    WHERE cardinality(CAST(:terms AS text[]))=0 OR hits>0
    ORDER BY hits DESC,(c.subject=CAST(:subject AS text)) DESC NULLS LAST,
             created_at DESC,material_id,page LIMIT 5
"""


async def search(
    db,
    household,
    child,
    terms,
    *,
    material=None,
    revision=None,
    page=None,
    subject=None,
    include_untagged=False,
    tag=None,
    exclude=None,
):
    terms = list(
        dict.fromkeys(unicodedata.normalize("NFKC", t).lower().strip() for t in terms if t.strip())
    )
    params = dict(
        h=household,
        s=child,
        terms=terms,
        id=material,
        revision=revision,
        page=page,
        subject=subject,
        untagged=include_untagged,
        tag=tag,
        exclude=exclude,
    )
    rows = await db.execute(text(SEARCH), params)
    return [Source.model_validate(row) for row in rows.mappings()]


def question_terms(question):
    words = re.findall(
        r"[\u3400-\u9fff]+|[a-zA-Z]{3,}|\d+", unicodedata.normalize("NFKC", question[:480]).lower()
    )
    stop = {
        "the",
        "and",
        "for",
        "are",
        "what",
        "how",
        "why",
        "does",
        "that",
        "with",
        "can",
        "please",
        "explain",
        "this",
        "question",
        "many",
    }
    terms = []
    for word in words:
        if word in stop:
            continue
        if "\u3400" <= word[0] <= "\u9fff" and len(word) > 2:
            terms.extend(word[i : i + 2] for i in range(len(word) - 1))
        else:
            terms.append(word)
    return list(dict.fromkeys(terms))[:16]
