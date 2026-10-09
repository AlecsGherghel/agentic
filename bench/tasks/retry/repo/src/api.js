async function fetchUser(id, http) {
  const res = await http.get(`/users/${id}`);
  return res.body;
}

module.exports = { fetchUser };
