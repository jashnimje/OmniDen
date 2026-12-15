// One and two dimensional arrays, initializers and sizeof.
const int ROWS = 3;
const int COLS = 4;
int grid[ROWS][COLS] = {
  {1, 2, 3, 4},
  {5, 6, 7, 8},
  {9, 10, 11, 12},
};
int partial[5] = {7, 8};
byte noSize[] = {1, 2, 3, 4, 5, 6};

int rowSum(int row[], int n) {
  int s = 0;
  for (int i = 0; i < n; i++) s += row[i];
  return s;
}

void setup() {
  Serial.begin(115200);
  int total = 0;
  for (int r = 0; r < ROWS; r++)
    for (int c = 0; c < COLS; c++) total += grid[r][c];
  Serial.println(total);
  Serial.println(grid[2][1]);
  Serial.println(rowSum(grid[1], COLS));
  Serial.println(sizeof(grid));
  Serial.println(sizeof(grid[0]));
  Serial.println(partial[1] + partial[4]);
  Serial.println(sizeof(noSize));
  int squares[10];
  for (int i = 0; i < 10; i++) squares[i] = i * i;
  Serial.println(squares[9]);
  float avg[3] = {1.5, 2.5, 3.5};
  Serial.println(avg[0] + avg[1] + avg[2]);
  long cube[2][2][2] = {{{1, 2}, {3, 4}}, {{5, 6}, {7, 8}}};
  Serial.println(cube[1][0][1]);
  int copy[4];
  for (int i = 0; i < 4; i++) copy[i] = grid[0][3 - i];
  Serial.println(copy[0] * 1000 + copy[3]);
}

void loop() {}
