def signup(form, db):
    user = {"email": form["email"].strip().lower(), "name": form.get("name", "")}
    db.append(user)
    return user
